import Foundation

/// Optional reminders beyond the daily summary. Each is opt-in and at most weekly,
/// except due-date reminders: one when preparation starts and one on the due day.
public struct NoticePreferences: Equatable, Sendable {
  public var hour: Int
  public var minute: Int
  public var review: Bool
  public var reviewWeekday: Int
  public var reviewHour: Int
  public var reviewMinute: Int
  public var inbox: Bool
  public var inboxWeekday: Int
  public var priorities: Bool
  public var prioritiesWeekday: Int
  public var dueReminders: Bool

  public init(
    hour: Int = 9, minute: Int = 0, review: Bool = false, reviewWeekday: Int = 1,
    reviewHour: Int = 18, reviewMinute: Int = 0, inbox: Bool = false, inboxWeekday: Int = 4,
    priorities: Bool = false, prioritiesWeekday: Int = 2, dueReminders: Bool = false
  ) {
    self.hour = min(23, max(0, hour))
    self.minute = min(59, max(0, minute))
    self.review = review
    self.reviewWeekday = min(7, max(1, reviewWeekday))
    self.reviewHour = min(23, max(0, reviewHour))
    self.reviewMinute = min(59, max(0, reviewMinute))
    self.inbox = inbox
    self.inboxWeekday = min(7, max(1, inboxWeekday))
    self.priorities = priorities
    self.prioritiesWeekday = min(7, max(1, prioritiesWeekday))
    self.dueReminders = dueReminders
  }
}

public struct PlannedNotice: Equatable, Sendable {
  public enum Kind: Equatable, Sendable {
    case review
    case inbox(Int)
    case priorities
    case prepare(UUID)
    case due(UUID)
  }
  public enum Trigger: Equatable, Sendable {
    case weekly(weekday: Int, hour: Int, minute: Int)
    case once(Date)
  }
  public let id: String
  public let kind: Kind
  public let trigger: Trigger
}

public enum NoticePlan {
  public static func make(
    tasks: [TaskItem], preferences: NoticePreferences, now: Date, calendar: Calendar,
    dueLimit: Int = 12
  ) -> [PlannedNotice] {
    var notices: [PlannedNotice] = []
    if preferences.review {
      notices.append(
        PlannedNotice(
          id: "review", kind: .review,
          trigger: .weekly(
            weekday: preferences.reviewWeekday, hour: preferences.reviewHour,
            minute: preferences.reviewMinute)))
    }
    let ideas = tasks.filter { $0.isInbox && $0.completedAt == nil }.count
    if preferences.inbox && ideas > 0 {
      notices.append(
        PlannedNotice(
          id: "inbox", kind: .inbox(ideas),
          trigger: .weekly(
            weekday: preferences.inboxWeekday, hour: preferences.hour, minute: preferences.minute)))
    }
    if preferences.priorities {
      notices.append(
        PlannedNotice(
          id: "priorities", kind: .priorities,
          trigger: .weekly(
            weekday: preferences.prioritiesWeekday, hour: preferences.hour,
            minute: preferences.minute)))
    }
    guard preferences.dueReminders, dueLimit > 0 else { return notices }
    func at(_ day: Date) -> Date? {
      calendar.date(
        bySettingHour: preferences.hour, minute: preferences.minute, second: 0,
        of: calendar.startOfDay(for: day))
    }
    var dated: [(Date, PlannedNotice)] = []
    for task in tasks
    where !task.isInbox && task.recurrence == nil && task.completedAt == nil {
      guard let due = task.dueDay(calendar: calendar) else { continue }
      if let start = task.prepareFrom(calendar: calendar).flatMap(at), start > now {
        dated.append(
          (start, PlannedNotice(id: "prep-\(task.id.uuidString)", kind: .prepare(task.id), trigger: .once(start))))
      }
      if let day = at(due), day > now {
        dated.append(
          (day, PlannedNotice(id: "due-\(task.id.uuidString)", kind: .due(task.id), trigger: .once(day))))
      }
    }
    notices += dated.sorted { $0.0 < $1.0 }.prefix(dueLimit).map(\.1)
    return notices
  }
}
