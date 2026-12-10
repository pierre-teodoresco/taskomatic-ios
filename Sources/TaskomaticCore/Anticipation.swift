import Foundation

public enum Horizon: Int, CaseIterable, Comparable, Sendable {
  case today, week, fortnight, later, unscheduled
  public static func < (lhs: Horizon, rhs: Horizon) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct AttentionEntry: Identifiable, Equatable, Sendable {
  public enum Kind: Equatable, Sendable {
    /// Something to do (now or on its date).
    case todo
    /// Due later, but its preparation window is open.
    case prepare
    /// A recurring task, with its next occurrence.
    case routine
    /// An idea still to organize.
    case idea
  }

  public let item: TaskItem
  public let kind: Kind
  public let horizon: Horizon
  /// The due date, or the next occurrence of a waiting routine.
  public let date: Date?
  public let prepareFrom: Date?
  public var id: UUID { item.id }
}

/// Groups everything that still matters by how soon it needs attention.
public enum Anticipation {
  public static func entries(for items: [TaskItem], now: Date, calendar: Calendar)
    -> [AttentionEntry]
  {
    let today = calendar.startOfDay(for: now)
    func horizon(for date: Date) -> Horizon {
      let days =
        calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
      if days <= 0 { return .today }
      if days <= 7 { return .week }
      if days <= 14 { return .fortnight }
      return .later
    }
    let entries = items.compactMap { item -> AttentionEntry? in
      if item.isInbox {
        guard item.completedAt == nil else { return nil }
        return AttentionEntry(
          item: item, kind: .idea, horizon: .unscheduled, date: nil, prepareFrom: nil)
      }
      if item.recurrence != nil {
        let next = item.isActive(at: now, calendar: calendar)
          ? today : item.nextActivation(calendar: calendar) ?? today
        return AttentionEntry(
          item: item, kind: .routine, horizon: horizon(for: next), date: next, prepareFrom: nil)
      }
      guard item.completedAt == nil else { return nil }
      guard let due = item.dueDay(calendar: calendar) else {
        return AttentionEntry(
          item: item, kind: .todo, horizon: .unscheduled, date: nil, prepareFrom: nil)
      }
      let prepareFrom = item.prepareFrom(calendar: calendar)
      let preparing = due > today && prepareFrom.map { today >= $0 } == true
      return AttentionEntry(
        item: item, kind: preparing ? .prepare : .todo, horizon: horizon(for: due), date: due,
        prepareFrom: prepareFrom)
    }
    return entries.sorted { lhs, rhs in
      switch (lhs.date, rhs.date) {
      case let (left?, right?) where left != right: return left < right
      case (.some, nil): return true
      case (nil, .some): return false
      default: return lhs.item.createdAt < rhs.item.createdAt
      }
    }
  }
}
