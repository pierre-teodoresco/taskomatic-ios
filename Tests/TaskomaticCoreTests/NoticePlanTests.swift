import Foundation
import TaskomaticCore
import Testing

struct NoticePlanTests {
  private var utc: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
  }
  private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
  private var now: Date { date("2026-12-09T10:00:00Z") }

  @Test func dueTasksGetOnePreparationAndOneDueDayReminder() {
    let due = date("2026-12-20T00:00:00Z")
    let task = TaskItem(title: "Renew passport", dueDate: due, leadDays: 7)
    let notices = NoticePlan.make(
      tasks: [task], preferences: NoticePreferences(dueReminders: true), now: now, calendar: utc)
    #expect(
      notices.map(\.trigger) == [
        .once(date("2026-12-13T09:00:00Z")), .once(date("2026-12-20T09:00:00Z")),
      ])
    #expect(notices.map(\.kind) == [.prepare(task.id), .due(task.id)])
  }

  @Test func pastPreparationDatesAndFinishedTasksAreNotReminded() {
    let task = TaskItem(title: "Gift", dueDate: date("2026-12-11T00:00:00Z"), leadDays: 7)
    let done = TaskItem(
      title: "Done", completedAt: now, dueDate: date("2026-12-12T00:00:00Z"), leadDays: 1)
    let idea = TaskItem(title: "Idea", dueDate: date("2026-12-12T00:00:00Z"), isInbox: true)
    let notices = NoticePlan.make(
      tasks: [task, done, idea], preferences: NoticePreferences(dueReminders: true), now: now,
      calendar: utc)
    #expect(notices.map(\.trigger) == [.once(date("2026-12-11T09:00:00Z"))])
  }

  @Test func dueRemindersAreCappedToTheNearestDates() {
    let tasks = (1...30).map {
      TaskItem(title: "T\($0)", dueDate: now.addingTimeInterval(Double($0) * 86_400), leadDays: 0)
    }
    let notices = NoticePlan.make(
      tasks: tasks, preferences: NoticePreferences(dueReminders: true), now: now, calendar: utc,
      dueLimit: 5)
    #expect(notices.count == 5)
    #expect(notices.first?.kind == .due(tasks[0].id))
  }

  @Test func weeklyNoticesAreOptionalAndInboxReminderNeedsIdeas() {
    let preferences = NoticePreferences(
      hour: 9, minute: 0, review: true, reviewWeekday: 1, reviewHour: 18, reviewMinute: 30,
      inbox: true, priorities: true, dueReminders: false)
    let none = NoticePlan.make(tasks: [], preferences: preferences, now: now, calendar: utc)
    #expect(
      none.map(\.trigger) == [.weekly(weekday: 1, hour: 18, minute: 30), .weekly(weekday: 2, hour: 9, minute: 0)])
    #expect(none.map(\.kind) == [.review, .priorities])
    let ideas = NoticePlan.make(
      tasks: [TaskItem(title: "Idea", isInbox: true)], preferences: preferences, now: now,
      calendar: utc)
    #expect(ideas.map(\.kind) == [.review, .inbox(1), .priorities])
    let off = NoticePlan.make(
      tasks: [TaskItem(title: "Idea", isInbox: true)], preferences: NoticePreferences(),
      now: now, calendar: utc)
    #expect(off.isEmpty)
  }

  @Test func dailySummaryLeavesIdeasOut() {
    let plan = ReminderPlan.make(
      tasks: [TaskItem(title: "Idea", isInbox: true), TaskItem(title: "Task")],
      schedule: ReminderSchedule(), now: now, calendar: utc)
    #expect(plan.reminders.first?.summary.titles == ["Task"])
    let ideasOnly = ReminderPlan.make(
      tasks: [TaskItem(title: "Idea", isInbox: true)], schedule: ReminderSchedule(), now: now,
      calendar: utc)
    #expect(ideasOnly.reminders.isEmpty)
  }
}
