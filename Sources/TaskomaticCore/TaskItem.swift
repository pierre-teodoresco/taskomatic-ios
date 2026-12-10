import Foundation

public struct TaskItem: Identifiable, Codable, Equatable, Sendable {
  public static let maximumLeadDays = 90

  public let id: UUID
  public var title: String
  public var note: String
  public let createdAt: Date
  public var completedAt: Date?
  public var recurrence: Recurrence?
  public private(set) var cycleID: UUID
  /// The responsibility this task belongs to; `nil` means no domain.
  public var domainID: UUID?
  /// The next concrete, physical step. Empty when not defined.
  public var nextAction: String
  /// Due day of a one-off task, stored with `CalendarDay`; read it with `dueDay(calendar:)`.
  public var dueDate: Date?
  /// Days of preparation before `dueDate`; the task surfaces as "to prepare" from then.
  public var leadDays: Int
  /// An idea captured in the inbox that still has to be organized.
  public var isInbox: Bool
  /// Any instant in the week for which the task was chosen as a priority.
  public var priorityWeek: Date?

  public init(
    id: UUID = UUID(), title: String, note: String = "", createdAt: Date = .now,
    completedAt: Date? = nil, recurrence: Recurrence? = nil, cycleID: UUID = UUID(),
    domainID: UUID? = nil, nextAction: String = "", dueDate: Date? = nil, leadDays: Int = 0,
    isInbox: Bool = false, priorityWeek: Date? = nil
  ) {
    self.id = id
    self.title = title
    self.note = note
    self.createdAt = createdAt
    self.completedAt = completedAt
    self.recurrence = recurrence
    self.cycleID = cycleID
    self.domainID = domainID
    self.nextAction = nextAction
    self.dueDate = dueDate
    self.leadDays = leadDays
    self.isInbox = isInbox
    self.priorityWeek = priorityWeek
  }

  private enum CodingKeys: String, CodingKey {
    case id, title, note, createdAt, completedAt, recurrence, cycleID, domainID, nextAction,
      dueDate, leadDays, isInbox, priorityWeek
  }

  /// Version 1 backups have none of the anticipation fields; they decode to their defaults.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(UUID.self, forKey: .id)
    title = try container.decode(String.self, forKey: .title)
    note = try container.decodeIfPresent(String.self, forKey: .note) ?? ""
    createdAt = try container.decode(Date.self, forKey: .createdAt)
    completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
    recurrence = try container.decodeIfPresent(Recurrence.self, forKey: .recurrence)
    cycleID = try container.decode(UUID.self, forKey: .cycleID)
    domainID = try container.decodeIfPresent(UUID.self, forKey: .domainID)
    nextAction = try container.decodeIfPresent(String.self, forKey: .nextAction) ?? ""
    dueDate = try container.decodeIfPresent(Date.self, forKey: .dueDate)
    leadDays = try container.decodeIfPresent(Int.self, forKey: .leadDays) ?? 0
    isInbox = try container.decodeIfPresent(Bool.self, forKey: .isInbox) ?? false
    priorityWeek = try container.decodeIfPresent(Date.self, forKey: .priorityWeek)
  }

  public var isRoutine: Bool { recurrence != nil }

  public func nextActivation(calendar: Calendar) -> Date? {
    guard let completedAt, let recurrence else { return nil }
    return recurrence.nextActivation(after: completedAt, calendar: calendar)
  }

  public func isActive(at date: Date, calendar: Calendar) -> Bool {
    guard completedAt != nil else { return true }
    guard let next = nextActivation(calendar: calendar) else { return false }
    return date >= next
  }

  /// Start of the due day in the calendar's time zone.
  public func dueDay(calendar: Calendar) -> Date? {
    dueDate.map { CalendarDay.local($0, calendar: calendar) }
  }

  /// First day on which the task should be prepared, when it has a due date and a lead time.
  public func prepareFrom(calendar: Calendar) -> Date? {
    guard let due = dueDay(calendar: calendar), leadDays > 0 else { return nil }
    return calendar.date(byAdding: .day, value: -leadDays, to: due).map(calendar.startOfDay)
  }

  public func isPriority(at date: Date, calendar: Calendar) -> Bool {
    guard let priorityWeek else { return false }
    return PlanningWeek.same(priorityWeek, date, calendar: calendar)
  }

  /// Identifies the completion cycle so an old delivered notification cannot complete a newer cycle.
  public var cycleToken: String { cycleID.uuidString }

  public mutating func complete(at date: Date) {
    completedAt = date
    cycleID = UUID()
  }
  public mutating func restore() {
    completedAt = nil
    cycleID = UUID()
  }
}
