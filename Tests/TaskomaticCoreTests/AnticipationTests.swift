import Foundation
import TaskomaticCore
import Testing

struct AnticipationTests {
  private var paris: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    calendar.firstWeekday = 2
    return calendar
  }
  private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
  /// A due day as stored, for the local day containing `text`.
  private func day(_ text: String) -> Date { CalendarDay.stored(date(text), calendar: paris) }
  private func local(_ text: String) -> Date { paris.startOfDay(for: date(text)) }

  // Wednesday 9 December 2026, 10:00 in Paris.
  private var now: Date { date("2026-12-09T09:00:00Z") }

  private func entry(_ item: TaskItem) -> AttentionEntry? {
    Anticipation.entries(for: [item], now: now, calendar: paris).first
  }

  @Test func datedTasksAreGroupedByHowSoonTheyAreDue() {
    #expect(entry(TaskItem(title: "Today", dueDate: day("2026-12-09T12:00:00Z")))?.horizon == .today)
    #expect(entry(TaskItem(title: "Late", dueDate: day("2026-12-01T12:00:00Z")))?.horizon == .today)
    #expect(entry(TaskItem(title: "Week", dueDate: day("2026-12-16T12:00:00Z")))?.horizon == .week)
    #expect(
      entry(TaskItem(title: "Fortnight", dueDate: day("2026-12-23T12:00:00Z")))?.horizon
        == .fortnight)
    #expect(entry(TaskItem(title: "Later", dueDate: day("2026-12-24T12:00:00Z")))?.horizon == .later)
    #expect(entry(TaskItem(title: "Someday"))?.horizon == .unscheduled)
  }

  @Test func aTaskEntersItsPreparationWindowBeforeItsDueDate() {
    // Due on 1 January with three weeks of preparation: visible from 11 December.
    let trip = TaskItem(title: "Trip", dueDate: day("2027-01-01T12:00:00Z"), leadDays: 21)
    #expect(entry(trip)?.kind == .todo)
    #expect(entry(trip)?.prepareFrom == local("2026-12-11T12:00:00Z"))
    let soon = Anticipation.entries(
      for: [trip], now: date("2026-12-11T07:00:00Z"), calendar: paris)
    #expect(soon.first?.kind == .prepare)
    #expect(soon.first?.horizon == .later)
    let dueDay = Anticipation.entries(
      for: [trip], now: date("2027-01-01T07:00:00Z"), calendar: paris)
    #expect(dueDay.first?.kind == .todo)
  }

  @Test func ideasRoutinesAndArchivedTasksAreDistinguished() {
    let idea = TaskItem(title: "Weekend idea", isInbox: true)
    #expect(entry(idea)?.kind == .idea)
    #expect(entry(idea)?.horizon == .unscheduled)
    let routine = TaskItem(
      title: "Clean the bathroom", completedAt: date("2026-12-07T18:00:00Z"),
      recurrence: Recurrence(interval: 1, unit: .week))
    #expect(entry(routine)?.kind == .routine)
    #expect(entry(routine)?.date == local("2026-12-14T12:00:00Z"))
    #expect(entry(routine)?.horizon == .week)
    let archived = TaskItem(title: "Done", completedAt: date("2026-12-01T10:00:00Z"))
    #expect(entry(archived) == nil)
  }

  @Test func entriesAreOrderedByDateWithUndatedItemsLast() {
    let items = [
      TaskItem(title: "Undated"),
      TaskItem(title: "Later", dueDate: day("2026-12-20T12:00:00Z")),
      TaskItem(title: "Sooner", dueDate: day("2026-12-10T12:00:00Z")),
    ]
    let titles = Anticipation.entries(for: items, now: now, calendar: paris).map(\.item.title)
    #expect(titles == ["Sooner", "Later", "Undated"])
  }

  @Test func weeklyPrioritiesBelongToTheirPlanningWeekOnly() {
    var task = TaskItem(title: "Call the bank")
    task.priorityWeek = now
    #expect(task.isPriority(at: date("2026-12-12T20:00:00Z"), calendar: paris))
    // Sunday already plans the next week.
    #expect(!task.isPriority(at: date("2026-12-13T09:00:00Z"), calendar: paris))
  }

  @Test func domainsNotReviewedForTwoWeeksNeedAttention() {
    let reviewed = Domain(name: "Maison", symbol: "house", lastReviewedAt: date("2026-12-01T10:00:00Z"))
    #expect(!reviewed.needsReview(at: now, calendar: paris))
    let stale = Domain(name: "Couple", symbol: "heart", lastReviewedAt: date("2026-11-20T10:00:00Z"))
    #expect(stale.needsReview(at: now, calendar: paris))
    #expect(Domain(name: "Santé", symbol: "leaf").needsReview(at: now, calendar: paris))
  }
}

struct PlanningWeekTests {
  private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

  @Test func aSundayEveningReviewPlansTheComingWeekInMondayFirstLocales() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    calendar.firstWeekday = 2
    var task = TaskItem(title: "Call the bank")
    task.priorityWeek = date("2026-12-13T17:00:00Z")  // Sunday 18:00
    #expect(task.isPriority(at: date("2026-12-13T19:00:00Z"), calendar: calendar))
    #expect(task.isPriority(at: date("2026-12-14T08:00:00Z"), calendar: calendar))
    #expect(task.isPriority(at: date("2026-12-19T20:00:00Z"), calendar: calendar))
    #expect(!task.isPriority(at: date("2026-12-20T09:00:00Z"), calendar: calendar))
  }

  @Test func aDueDayStaysTheSameDayInAnotherTimeZone() {
    var paris = Calendar(identifier: .gregorian)
    paris.timeZone = TimeZone(identifier: "Europe/Paris")!
    var newYork = Calendar(identifier: .gregorian)
    newYork.timeZone = TimeZone(identifier: "America/New_York")!
    let chosen = paris.date(from: DateComponents(year: 2026, month: 12, day: 20))!
    let task = TaskItem(title: "Passport", dueDate: CalendarDay.stored(chosen, calendar: paris))
    let inNewYork = task.dueDay(calendar: newYork)!
    #expect(newYork.dateComponents([.year, .month, .day], from: inNewYork) == DateComponents(year: 2026, month: 12, day: 20))
    #expect(task.dueDay(calendar: paris) == chosen)
  }
}
