import Foundation
import SwiftData
import TaskomaticCore

// CloudKit-compatible records: every attribute has a default or is optional, there are no
// unique constraints and no relationships. New attributes are additive, so existing stores
// migrate in place with lightweight migration.

@Model
final class TaskRecord {
  var id: UUID = UUID()
  var title: String = ""
  var note: String = ""
  var createdAt: Date = Date.now
  var completedAt: Date?
  var recurrenceInterval: Int = 1
  var recurrenceUnit: String?
  var cycleID: UUID = UUID()
  var domainID: UUID?
  var nextAction: String = ""
  var dueDate: Date?
  var leadDays: Int = 0
  var isInbox: Bool = false
  var priorityWeek: Date?

  init(item: TaskItem) {
    id = item.id
    title = item.title
    note = item.note
    createdAt = item.createdAt
    completedAt = item.completedAt
    cycleID = item.cycleID
    recurrenceInterval = item.recurrence?.interval ?? 1
    recurrenceUnit = item.recurrence?.unit.rawValue
    domainID = item.domainID
    nextAction = item.nextAction
    dueDate = item.dueDate
    leadDays = item.leadDays
    isInbox = item.isInbox
    priorityWeek = item.priorityWeek
  }

  var recurrence: Recurrence? {
    recurrenceUnit.flatMap(Recurrence.Unit.init(rawValue:)).map {
      Recurrence(interval: recurrenceInterval, unit: $0)
    }
  }

  var item: TaskItem {
    TaskItem(
      id: id, title: title, note: note, createdAt: createdAt, completedAt: completedAt,
      recurrence: recurrence, cycleID: cycleID, domainID: domainID, nextAction: nextAction,
      dueDate: dueDate, leadDays: min(TaskItem.maximumLeadDays, max(0, leadDays)),
      isInbox: isInbox, priorityWeek: priorityWeek)
  }
}

@Model
final class DomainRecord {
  var id: UUID = UUID()
  var name: String = ""
  var symbol: String = "circle"
  var sortIndex: Int = 0
  var createdAt: Date = Date.now
  var lastReviewedAt: Date?

  init(domain: Domain) {
    id = domain.id
    name = domain.name
    symbol = domain.symbol
    sortIndex = domain.sortIndex
    createdAt = domain.createdAt
    lastReviewedAt = domain.lastReviewedAt
  }

  var domain: Domain {
    Domain(
      id: id, name: name, symbol: symbol, sortIndex: sortIndex, createdAt: createdAt,
      lastReviewedAt: lastReviewedAt)
  }
}
