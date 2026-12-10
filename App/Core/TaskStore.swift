import Foundation
import Observation
import SwiftData
import TaskomaticCore

@MainActor @Observable
final class TaskStore {
  private let container: ModelContainer
  static let models: [any PersistentModel.Type] = [TaskRecord.self, DomainRecord.self]
  private(set) var items: [TaskItem] = []
  private(set) var domains: [Domain] = []
  private(set) var revision = 0
  var error: Error?

  init(container: ModelContainer) throws {
    self.container = container
    try reload()
  }

  func reload() throws {
    let context = ModelContext(container)
    items = try context.fetch(FetchDescriptor<TaskRecord>(sortBy: [SortDescriptor(\.createdAt)]))
      .map(\.item)
    domains = try Self.fetchDomains(in: context)
    revision += 1
  }

  /// Sorted domains. Default domains seeded on two devices share an ID; sync may then hold
  /// two records for one domain, so only the first is shown.
  private static func fetchDomains(in context: ModelContext) throws -> [Domain] {
    var seen = Set<UUID>()
    return try context.fetch(
      FetchDescriptor<DomainRecord>(
        sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.createdAt)])
    )
    .map(\.domain)
    .filter { seen.insert($0.id).inserted }
  }

  func exportBackup() throws -> Data {
    let context = ModelContext(container)
    let current = try context.fetch(
      FetchDescriptor<TaskRecord>(sortBy: [SortDescriptor(\.createdAt)])
    )
    .map(\.item)
    return try TaskBackup(items: current, domains: Self.fetchDomains(in: context)).encoded()
  }

  /// Restores only missing IDs. Re-read at confirmation time; a preview may be stale.
  @discardableResult
  func restoreBackup(_ backup: TaskBackup) throws -> Int {
    let context = ModelContext(container)
    context.autosaveEnabled = false
    let existing = Set(try context.fetch(FetchDescriptor<TaskRecord>()).map(\.id))
    let existingDomains = Set(try context.fetch(FetchDescriptor<DomainRecord>()).map(\.id))
    for domain in backup.domains where !existingDomains.contains(domain.id) {
      context.insert(DomainRecord(domain: domain))
    }
    let knownDomains = existingDomains.union(backup.domains.map(\.id))
    let missing = backup.items.filter { !existing.contains($0.id) }
    let now = Date.now
    var prioritySlots = try context.fetch(FetchDescriptor<TaskRecord>()).map(\.item)
      .filter { Self.holdsPrioritySlot($0, at: now) }.count
    for item in missing {
      // An import never pushes this week's priorities past the limit.
      var priorityWeek = item.priorityWeek
      if Self.holdsPrioritySlot(item, at: now) {
        if prioritySlots >= Self.maximumPriorities { priorityWeek = nil } else { prioritySlots += 1 }
      } else if item.recurrence != nil {
        priorityWeek = nil  // A waiting routine would otherwise return as an extra priority.
      }
      // A new cycle invalidates old notification actions; unknown domains become "no domain".
      let restored = TaskItem(
        id: item.id, title: item.title, note: item.note, createdAt: item.createdAt,
        completedAt: item.completedAt, recurrence: item.recurrence,
        domainID: item.domainID.flatMap { knownDomains.contains($0) ? $0 : nil },
        nextAction: item.nextAction, dueDate: item.dueDate, leadDays: item.leadDays,
        isInbox: item.isInbox, priorityWeek: priorityWeek)
      context.insert(TaskRecord(item: restored))
    }
    try commit(context)
    return missing.count
  }

  private func commit(_ context: ModelContext) throws {
    do { try context.save() } catch {
      context.rollback()
      throw error
    }
    // Persistence already succeeded. A refresh failure must not invite a duplicate insertion.
    do { try reload() } catch { self.error = StoreError.refreshAfterSave }
  }

  @discardableResult
  func add(title: String, note: String = "", recurrence: Recurrence? = nil) throws -> UUID {
    try add(TaskDraft(title: title, note: note, recurrence: recurrence))
  }

  @discardableResult
  func add(_ draft: TaskDraft) throws -> UUID {
    var draft = draft.normalized()
    guard !draft.title.isEmpty else { throw StoreError.emptyTitle }
    let context = ModelContext(container)
    context.autosaveEnabled = false
    if let domainID = draft.domainID, try domainRecords(domainID, in: context, required: false).isEmpty {
      // The domain was deleted (here or on another device) while it was selected.
      draft.domainID = nil
    }
    let item = TaskItem(
      title: draft.title, note: draft.note, recurrence: draft.recurrence,
      domainID: draft.domainID, nextAction: draft.nextAction, dueDate: draft.dueDate,
      leadDays: draft.leadDays, isInbox: draft.isInbox)
    context.insert(TaskRecord(item: item))
    try commit(context)
    return item.id
  }

  func edit(
    original: TaskItem, title: String, note: String, recurrence: Recurrence?, at date: Date = .now
  ) throws {
    var draft = TaskDraft(item: original)
    draft.title = title
    draft.note = note
    draft.recurrence = recurrence
    try edit(original: original, draft: draft, at: date)
  }

  func edit(original: TaskItem, draft: TaskDraft, at date: Date = .now) throws {
    let draft = draft.normalized()
    let before = TaskDraft(item: original).normalized()
    guard !draft.title.isEmpty else { throw StoreError.emptyTitle }
    let context = ModelContext(container)
    context.autosaveEnabled = false
    let record = try find(original.id, in: context)
    // Only fields edited in this form are written. Synced completion and unrelated
    // content changes remain authoritative in the fresh context.
    if draft.title != before.title { record.title = draft.title }
    if draft.note != before.note { record.note = draft.note }
    if draft.domainID != before.domainID { record.domainID = draft.domainID }
    if draft.nextAction != before.nextAction { record.nextAction = draft.nextAction }
    if draft.dueDate != before.dueDate { record.dueDate = draft.dueDate }
    if draft.leadDays != before.leadDays { record.leadDays = draft.leadDays }
    if draft.isInbox != before.isInbox { record.isInbox = draft.isInbox }
    if draft.recurrence != before.recurrence {
      if record.completedAt != nil && record.item.isActive(at: date, calendar: .current) {
        // Editing the cadence must not complete or postpone an already-active cycle.
        record.completedAt = nil
        record.cycleID = UUID()
      }
      record.recurrenceInterval = draft.recurrence?.interval ?? 1
      record.recurrenceUnit = draft.recurrence?.unit.rawValue
      if draft.recurrence != nil {
        // Routines are scheduled by their cadence, not by a due date.
        record.dueDate = nil
        record.leadDays = 0
      }
    }
    // A new cadence or leaving the inbox can make a starred task active again.
    try keepPriorityLimit(for: record, in: context, at: date)
    try commit(context)
  }

  func setNextAction(id: UUID, _ text: String) throws {
    let context = ModelContext(container)
    context.autosaveEnabled = false
    let record = try find(id, in: context)
    record.nextAction = text.trimmingCharacters(in: .whitespacesAndNewlines)
    try commit(context)
  }

  /// Marks a task as one of this week's priorities (at most three active ones).
  func setPriority(id: UUID, _ enabled: Bool, at date: Date = .now) throws {
    let context = ModelContext(container)
    context.autosaveEnabled = false
    let record = try find(id, in: context)
    if enabled {
      let current = try context.fetch(FetchDescriptor<TaskRecord>()).map(\.item).filter {
        $0.id != id && Self.holdsPrioritySlot($0, at: date)
      }
      guard current.count < Self.maximumPriorities else { throw StoreError.tooManyPriorities }
      record.priorityWeek = date
    } else {
      record.priorityWeek = nil
    }
    try commit(context)
  }

  static let maximumPriorities = 3

  /// Only active tasks hold one of this week's priority slots. Completing a routine fulfils
  /// its priority (see `complete`), so no waiting task keeps a slot the user cannot see.
  static func holdsPrioritySlot(_ item: TaskItem, at date: Date) -> Bool {
    item.isPriority(at: date, calendar: .current) && !item.isInbox
      && item.isActive(at: date, calendar: .current)
  }

  /// A task coming back while three other priorities are active loses its priority.
  private func keepPriorityLimit(
    for record: TaskRecord, in context: ModelContext, at date: Date = .now
  ) throws {
    guard record.item.isPriority(at: date, calendar: .current) else { return }
    let others = try context.fetch(FetchDescriptor<TaskRecord>()).map(\.item).filter {
      $0.id != record.id && Self.holdsPrioritySlot($0, at: date)
    }
    if others.count >= Self.maximumPriorities { record.priorityWeek = nil }
  }

  // MARK: Domains

  /// Inserts the suggested domains, only into a store without any domain. Callers seed once
  /// per device; a device seeding before iCloud delivers deletions can still bring one back.
  func seedDefaultDomains(name: (String) -> String) {
    perform {
      let context = ModelContext(container)
      context.autosaveEnabled = false
      let existing = Set(try context.fetch(FetchDescriptor<DomainRecord>()).map(\.id))
      guard existing.isEmpty else { return }
      for (index, value) in Domain.defaults.enumerated() where !existing.contains(value.id) {
        context.insert(
          DomainRecord(
            domain: Domain(
              id: value.id, name: name(value.key), symbol: value.symbol, sortIndex: index)))
      }
      try commit(context)
    }
  }

  @discardableResult
  func addDomain(name: String, symbol: String) throws -> UUID {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { throw StoreError.emptyTitle }
    let context = ModelContext(container)
    context.autosaveEnabled = false
    let last = try context.fetch(FetchDescriptor<DomainRecord>()).map(\.sortIndex).max() ?? -1
    let domain = Domain(name: name, symbol: symbol, sortIndex: last + 1)
    context.insert(DomainRecord(domain: domain))
    try commit(context)
    return domain.id
  }

  func updateDomain(id: UUID, name: String, symbol: String) throws {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { throw StoreError.emptyTitle }
    let context = ModelContext(container)
    context.autosaveEnabled = false
    for record in try domainRecords(id, in: context) {
      record.name = name
      record.symbol = symbol
    }
    try commit(context)
  }

  func markReviewed(domain id: UUID, at date: Date = .now) throws {
    let context = ModelContext(container)
    context.autosaveEnabled = false
    for record in try domainRecords(id, in: context) { record.lastReviewedAt = date }
    try commit(context)
  }

  /// Deletes a domain; its tasks are kept without a domain in the same save.
  func deleteDomain(_ id: UUID) throws {
    let context = ModelContext(container)
    context.autosaveEnabled = false
    for record in try domainRecords(id, in: context) { context.delete(record) }
    let linked = FetchDescriptor<TaskRecord>(predicate: #Predicate { $0.domainID == id })
    for task in try context.fetch(linked) { task.domainID = nil }
    try commit(context)
  }

  private func domainRecords(_ id: UUID, in context: ModelContext, required: Bool = true) throws
    -> [DomainRecord]
  {
    let records = try context.fetch(
      FetchDescriptor<DomainRecord>(predicate: #Predicate { $0.id == id }))
    guard !records.isEmpty || !required else { throw StoreError.missingTask }
    return records
  }

  @discardableResult
  func complete(id: UUID, expectedCycle: String, at date: Date = .now) throws -> CompletionUndo? {
    let context = ModelContext(container)
    context.autosaveEnabled = false
    let record = try find(id, in: context)
    guard record.item.cycleToken == expectedCycle,
      record.item.isActive(at: date, calendar: .current)
    else {
      try reload()
      return nil
    }
    let previous = record.completedAt
    let previousPriority = record.priorityWeek
    record.completedAt = date
    record.cycleID = UUID()
    // A routine done this week has fulfilled its priority; it comes back without a star.
    if record.recurrence != nil { record.priorityWeek = nil }
    let undo = CompletionUndo(
      taskID: id, appliedCycleID: record.cycleID, previousCompletedAt: previous,
      previousPriorityWeek: previousPriority)
    try commit(context)
    return undo
  }

  func restore(id: UUID, expectedCycle: String) throws {
    let context = ModelContext(container)
    context.autosaveEnabled = false
    let record = try find(id, in: context)
    if record.item.cycleToken == expectedCycle {
      record.completedAt = nil
      record.cycleID = UUID()
      try keepPriorityLimit(for: record, in: context)
      try commit(context)
      return
    }
    try reload()
  }

  func undoCompletion(_ undo: CompletionUndo) throws {
    let context = ModelContext(container)
    context.autosaveEnabled = false
    let record = try find(undo.taskID, in: context)
    if record.cycleID == undo.appliedCycleID {
      record.completedAt = undo.previousCompletedAt
      record.priorityWeek = undo.previousPriorityWeek
      record.cycleID = UUID()
      try keepPriorityLimit(for: record, in: context)
      try commit(context)
      return
    }
    try reload()
  }

  private func find(_ id: UUID, in context: ModelContext) throws -> TaskRecord {
    let descriptor = FetchDescriptor<TaskRecord>(predicate: #Predicate { $0.id == id })
    guard let record = try context.fetch(descriptor).first else { throw StoreError.missingTask }
    return record
  }

  func delete(_ id: UUID) throws {
    let context = ModelContext(container)
    context.autosaveEnabled = false
    let descriptor = FetchDescriptor<TaskRecord>(predicate: #Predicate { $0.id == id })
    for record in try context.fetch(descriptor) { context.delete(record) }
    try commit(context)
  }

  /// Reinserts a task removed by `delete`, keeping its identity, dates and recurrence.
  /// Does nothing if a task with the same ID exists again (for example, through sync).
  func undoDeletion(_ item: TaskItem) throws {
    try restoreBackup(TaskBackup(items: [item]))
  }

  func perform(_ operation: () throws -> Void) {
    do { try operation() } catch { self.error = error }
  }

  enum StoreError: Error {
    case emptyTitle, missingTask, refreshAfterSave, tooManyPriorities
  }
}

/// The editable fields of a task, as entered in a form.
struct TaskDraft: Equatable {
  var title: String
  var note: String = ""
  var recurrence: Recurrence? = nil
  var domainID: UUID? = nil
  var nextAction: String = ""
  var dueDate: Date? = nil
  var leadDays: Int = 0
  var isInbox: Bool = false

  init(
    title: String, note: String = "", recurrence: Recurrence? = nil, domainID: UUID? = nil,
    isInbox: Bool = false
  ) {
    self.title = title
    self.note = note
    self.recurrence = recurrence
    self.domainID = domainID
    self.isInbox = isInbox
  }

  init(item: TaskItem) {
    title = item.title
    note = item.note
    recurrence = item.recurrence
    domainID = item.domainID
    nextAction = item.nextAction
    dueDate = item.dueDay(calendar: .current)
    leadDays = item.leadDays
    isInbox = item.isInbox
  }

  /// The stored form: trimmed text, the due date as a time-zone-free calendar day, and no due
  /// date on routines. `dueDate` holds a local date before normalization. Normalize once.
  func normalized(calendar: Calendar = .current) -> TaskDraft {
    var draft = self
    draft.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    draft.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
    draft.nextAction = nextAction.trimmingCharacters(in: .whitespacesAndNewlines)
    draft.dueDate =
      recurrence == nil ? dueDate.map { CalendarDay.stored($0, calendar: calendar) } : nil
    draft.leadDays = draft.dueDate == nil ? 0 : min(TaskItem.maximumLeadDays, max(0, leadDays))
    return draft
  }
}

struct CompletionUndo: Identifiable {
  let taskID: UUID
  let appliedCycleID: UUID
  let previousCompletedAt: Date?
  var previousPriorityWeek: Date? = nil
  var id: UUID { appliedCycleID }
}
