import Foundation
import Observation
import TaskomaticCore
@preconcurrency import UserNotifications

@MainActor @Observable
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
  private let center = UNUserNotificationCenter.current()
  private var worker: Task<Void, Never>?
  private(set) var authorization: UNAuthorizationStatus = .notDetermined
  private(set) var plan: ReminderPlan?
  private(set) var error: Error?
  var onComplete: ((UUID, String) async -> Void)?
  var onOpen: ((AppRoute) -> Void)?

  override init() {
    super.init()
    center.delegate = self
  }

  func refreshAuthorization() async {
    authorization = await center.notificationSettings().authorizationStatus
  }

  func requestAuthorization() async -> Bool {
    do {
      let granted = try await center.requestAuthorization(options: [.alert, .sound])
      await refreshAuthorization()
      return granted
    } catch {
      self.error = error
      return false
    }
  }

  func reschedule(
    tasks: [TaskItem], schedule: ReminderSchedule, notices: NoticePreferences = NoticePreferences(),
    strings: AppStrings
  ) async {
    guard !Task.isCancelled else { return }
    let previous = worker
    previous?.cancel()
    let next = Task { [weak self] in
      await previous?.value
      guard !Task.isCancelled, let self else { return }
      await self.replace(tasks: tasks, schedule: schedule, notices: notices, strings: strings)
    }
    worker = next
    await withTaskCancellationHandler {
      await next.value
    } onCancel: {
      next.cancel()
    }
  }

  private func replace(
    tasks: [TaskItem], schedule: ReminderSchedule, notices: NoticePreferences, strings: AppStrings
  ) async {
    await refreshAuthorization()
    guard !Task.isCancelled else { return }
    let action = UNNotificationAction(
      identifier: "complete", title: strings("notification.complete"),
      options: [.authenticationRequired])
    center.setNotificationCategories([
      UNNotificationCategory(identifier: "single-task", actions: [action], intentIdentifiers: [])
    ])
    let authorized = [.authorized, .provisional, .ephemeral].contains(authorization)
    let extra =
      authorized
      ? NoticePlan.make(tasks: tasks, preferences: notices, now: .now, calendar: .current) : []
    // The daily summary and the optional notices share the 63 slots left beside the preview.
    let nextPlan =
      schedule.enabled && authorized
      ? ReminderPlan.make(
        tasks: tasks, schedule: schedule, now: .now, calendar: .current,
        limit: max(1, 60 - extra.count)) : nil
    var requests = (nextPlan?.reminders ?? []).map { reminder in
      let components: DateComponents
      let repeats: Bool
      switch reminder.trigger {
      case .daily:
        components = DateComponents(hour: schedule.hour, minute: schedule.minute)
        repeats = true
      case .weekly(let weekday):
        components = DateComponents(hour: schedule.hour, minute: schedule.minute, weekday: weekday)
        repeats = true
      case .once(let date):
        components = Calendar.current.dateComponents(
          [.year, .month, .day, .hour, .minute], from: date)
        repeats = false
      }
      return UNNotificationRequest(
        identifier: "taskomatic.\(reminder.id)",
        content: content(for: reminder.summary, strings: strings),
        trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: repeats))
    }
    requests += extra.compactMap { notice in
      noticeRequest(notice, tasks: tasks, strings: strings)
    }
    do {
      try await NotificationReconciler.replace(
        requests, in: SystemNotificationQueue(center: center))
      plan = nextPlan
      error = nil
    } catch {
      // A partial renewal must not advertise coverage that has not been verified.
      plan = nil
      self.error = error
    }
  }

  private func content(for summary: ReminderSummary, strings: AppStrings)
    -> UNMutableNotificationContent
  {
    let content = UNMutableNotificationContent()
    content.sound = .default
    content.threadIdentifier = "taskomatic.daily"
    switch summary.count {
    case 1:
      content.title = strings("notification.single.title")
      content.body = trimmedTitle(summary.titles.first ?? "")
      if let id = summary.taskIDs.first, let cycle = summary.singleTaskCycle {
        content.categoryIdentifier = "single-task"
        content.userInfo = ["taskID": id.uuidString, "cycle": cycle]
      }
    case 2:
      content.title = strings("notification.two.title")
      content.body = summary.titles.map { "• " + trimmedTitle($0) }.joined(separator: "\n")
    default:
      content.title = strings("notification.many.title")
      content.body = strings("notification.many.body", summary.count)
    }
    return content
  }

  private func noticeRequest(_ notice: PlannedNotice, tasks: [TaskItem], strings: AppStrings)
    -> UNNotificationRequest?
  {
    let content = UNMutableNotificationContent()
    content.sound = .default
    switch notice.kind {
    case .review:
      content.title = strings("notice.review.title")
      content.body = strings("notice.review.body")
      content.threadIdentifier = "taskomatic.review"
      content.userInfo = ["route": AppRoute.review.rawValue]
    case .inbox(let count):
      content.title = strings("notice.inbox.title")
      content.body = strings(count == 1 ? "notice.inbox.one" : "notice.inbox.many", count)
      content.threadIdentifier = "taskomatic.inbox"
      content.userInfo = ["route": AppRoute.inbox.rawValue]
    case .priorities:
      content.title = strings("notice.priorities.title")
      content.body = strings("notice.priorities.body")
      content.threadIdentifier = "taskomatic.review"
    case .prepare(let id):
      guard let task = tasks.first(where: { $0.id == id }),
        let due = task.dueDay(calendar: .current)
      else {
        return nil
      }
      content.title = strings("notice.prepare.title")
      content.body = strings(
        "notice.prepare.body", trimmedTitle(task.title),
        due.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(strings.locale)))
      content.threadIdentifier = "taskomatic.anticipation"
      content.userInfo = ["route": AppRoute.anticipation.rawValue]
    case .due(let id):
      guard let task = tasks.first(where: { $0.id == id }) else { return nil }
      content.title = strings("notice.due.title")
      content.body =
        task.nextAction.isEmpty
        ? trimmedTitle(task.title)
        : strings("notice.due.next", trimmedTitle(task.title), trimmedTitle(task.nextAction))
      content.threadIdentifier = "taskomatic.anticipation"
      content.categoryIdentifier = "single-task"
      content.userInfo = ["taskID": task.id.uuidString, "cycle": task.cycleToken]
    }
    let trigger: UNCalendarNotificationTrigger
    switch notice.trigger {
    case .weekly(let weekday, let hour, let minute):
      trigger = UNCalendarNotificationTrigger(
        dateMatching: DateComponents(hour: hour, minute: minute, weekday: weekday), repeats: true)
    case .once(let date):
      trigger = UNCalendarNotificationTrigger(
        dateMatching: Calendar.current.dateComponents(
          [.year, .month, .day, .hour, .minute], from: date), repeats: false)
    }
    return UNNotificationRequest(
      identifier: "taskomatic.notice.\(notice.id)", content: content, trigger: trigger)
  }

  private func trimmedTitle(_ title: String) -> String {
    let title = title.split(whereSeparator: \.isNewline).joined(separator: " ")
    return title.count > 140 ? String(title.prefix(139)) + "…" : title
  }

  func sendTest(strings: AppStrings) async -> Bool {
    await refreshAuthorization()
    guard [.authorized, .provisional, .ephemeral].contains(authorization) else { return false }
    let content = UNMutableNotificationContent()
    content.title = strings("notification.test.title")
    content.body = strings("notification.test.body")
    content.sound = .default
    do {
      try await center.add(
        UNNotificationRequest(
          identifier: "taskomatic.test", content: content,
          trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)))
      return true
    } catch {
      self.error = error
      return false
    }
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    [.banner, .list, .sound]
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
      let raw = response.notification.request.content.userInfo["route"] as? String,
      let route = AppRoute(rawValue: raw)
    {
      await MainActor.run { onOpen?(route) }
      return
    }
    guard response.actionIdentifier == "complete",
      let rawID = response.notification.request.content.userInfo["taskID"] as? String,
      let id = UUID(uuidString: rawID),
      let cycle = response.notification.request.content.userInfo["cycle"] as? String
    else { return }
    await handleCompletion(id: id, cycle: cycle)
  }

  private func handleCompletion(id: UUID, cycle: String) async { await onComplete?(id, cycle) }
}
