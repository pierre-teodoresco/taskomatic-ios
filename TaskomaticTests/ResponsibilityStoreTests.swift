import SwiftData
import TaskomaticCore
import XCTest

@testable import Taskomatic

@MainActor
final class ResponsibilityStoreTests: XCTestCase {
  private func makeStore() throws -> (TaskStore, ModelContainer) {
    let container = try ModelContainer(
      for: TaskRecord.self, DomainRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    return (try TaskStore(container: container), container)
  }

  func testDefaultDomainsAreSeededOnceWithStableIdentifiers() throws {
    let (store, container) = try makeStore()
    store.seedDefaultDomains { "name.\($0)" }
    let other = try TaskStore(container: container)
    other.seedDefaultDomains { "other.\($0)" }
    try store.reload()
    XCTAssertEqual(store.domains.count, 6)
    XCTAssertEqual(store.domains.first?.name, "name.home")
    XCTAssertEqual(Set(store.domains.map(\.id)), Set(Domain.defaults.map(\.id)))
  }

  func testDeletingADomainKeepsItsTasksWithoutDomain() throws {
    let (store, _) = try makeStore()
    let domain = try store.addDomain(name: "Maison", symbol: "house")
    var draft = TaskDraft(title: "Changer l’ampoule")
    draft.domainID = domain
    let id = try store.add(draft)
    XCTAssertEqual(store.items.first?.domainID, domain)
    try store.deleteDomain(domain)
    XCTAssertTrue(store.domains.isEmpty)
    XCTAssertEqual(store.items.first?.id, id)
    XCTAssertNil(store.items.first?.domainID)
  }

  func testOrganizingAnIdeaTurnsItIntoAScheduledTask() throws {
    let (store, _) = try makeStore()
    let domain = try store.addDomain(name: "Couple", symbol: "heart")
    try store.add(TaskDraft(title: "Week-end à deux", note: "Printemps", isInbox: true))
    let idea = try XCTUnwrap(store.items.first)
    XCTAssertTrue(idea.isInbox)
    var draft = TaskDraft(item: idea)
    draft.isInbox = false
    draft.domainID = domain
    draft.nextAction = "Comparer trois destinations accessibles depuis Toulouse"
    draft.dueDate = Date(timeIntervalSince1970: 1_790_000_000)
    draft.leadDays = 14
    try store.edit(original: idea, draft: draft)
    let task = try XCTUnwrap(store.items.first)
    XCTAssertFalse(task.isInbox)
    XCTAssertEqual(task.note, "Printemps")
    XCTAssertEqual(task.domainID, domain)
    XCTAssertEqual(task.leadDays, 14)
    XCTAssertEqual(task.dueDay(calendar: .current), Calendar.current.startOfDay(for: draft.dueDate!))
    XCTAssertEqual(task.nextAction, "Comparer trois destinations accessibles depuis Toulouse")
  }

  func testRoutinesDoNotKeepADueDate() throws {
    let (store, _) = try makeStore()
    var draft = TaskDraft(title: "Point administratif")
    draft.dueDate = Date(timeIntervalSince1970: 1_790_000_000)
    draft.leadDays = 3
    draft.recurrence = Recurrence(interval: 1, unit: .month)
    try store.add(draft)
    XCTAssertNil(store.items.first?.dueDate)
    XCTAssertEqual(store.items.first?.leadDays, 0)
  }

  func testNextActionCanBeChangedWithoutTouchingOtherEdits() throws {
    let (store, container) = try makeStore()
    let id = try store.add(TaskDraft(title: "Impôts"))
    let other = try TaskStore(container: container)
    let snapshot = try XCTUnwrap(other.items.first)
    var draft = TaskDraft(item: snapshot)
    draft.note = "Avant le 15"
    try other.edit(original: snapshot, draft: draft)
    try store.setNextAction(id: id, "Retrouver l’avis de l’an dernier")
    XCTAssertEqual(store.items.first?.nextAction, "Retrouver l’avis de l’an dernier")
    XCTAssertEqual(store.items.first?.note, "Avant le 15")
  }

  func testAtMostThreeWeeklyPriorities() throws {
    let (store, _) = try makeStore()
    let now = Date(timeIntervalSince1970: 1_780_000_000)
    let ids = try (1...4).map { try store.add(TaskDraft(title: "P\($0)")) }
    for id in ids.prefix(3) { try store.setPriority(id: id, true, at: now) }
    XCTAssertThrowsError(try store.setPriority(id: ids[3], true, at: now)) {
      XCTAssertEqual($0 as? TaskStore.StoreError, .tooManyPriorities)
    }
    // Last week's priorities do not count against this week.
    let nextWeek = now.addingTimeInterval(7 * 86_400)
    try store.setPriority(id: ids[3], true, at: nextWeek)
    try store.setPriority(id: ids[0], false, at: now)
    XCTAssertEqual(store.items.filter { $0.isPriority(at: now, calendar: .current) }.count, 2)
  }

  func testDefaultsAreNotSeededIntoAStoreThatAlreadyHasDomains() throws {
    let (store, _) = try makeStore()
    try store.addDomain(name: "Voiture", symbol: "car")
    store.seedDefaultDomains { $0 }
    XCTAssertEqual(store.domains.map(\.name), ["Voiture"])
  }

  func testATaskAddedForADeletedDomainHasNoDomain() throws {
    let (store, _) = try makeStore()
    let domain = try store.addDomain(name: "Maison", symbol: "house")
    try store.deleteDomain(domain)
    try store.add(TaskDraft(title: "Ampoule", domainID: domain))
    XCTAssertNil(store.items.first?.domainID)
  }

  func testRestoringATaskCannotCreateAFourthPriority() throws {
    let (store, _) = try makeStore()
    let ids = try (1...4).map { try store.add(TaskDraft(title: "P\($0)")) }
    for id in ids.prefix(3) { try store.setPriority(id: id, true) }
    let first = try XCTUnwrap(store.items.first { $0.id == ids[0] })
    try store.complete(id: first.id, expectedCycle: first.cycleToken)
    try store.setPriority(id: ids[3], true)
    let completed = try XCTUnwrap(store.items.first { $0.id == ids[0] })
    try store.restore(id: completed.id, expectedCycle: completed.cycleToken)
    let active = store.items.filter {
      $0.isPriority(at: .now, calendar: .current) && $0.isActive(at: .now, calendar: .current)
    }
    XCTAssertEqual(active.count, 3)
  }

  func testDomainReviewIsRecorded() throws {
    let (store, _) = try makeStore()
    let id = try store.addDomain(name: "Finances", symbol: "eurosign.circle")
    let now = Date(timeIntervalSince1970: 1_780_000_000)
    try store.markReviewed(domain: id, at: now)
    XCTAssertEqual(store.domains.first?.lastReviewedAt, now)
    try store.updateDomain(id: id, name: "Argent", symbol: "banknote")
    XCTAssertEqual(store.domains.first?.name, "Argent")
    XCTAssertEqual(store.domains.first?.lastReviewedAt, now)
  }

  func testBackupRestoresDomainsAndDropsUnknownDomainLinks() throws {
    let (store, _) = try makeStore()
    let domain = Domain(name: "Maison", symbol: "house")
    let backup = try TaskBackup(
      items: [
        TaskItem(title: "Linked", domainID: domain.id, nextAction: "Appeler", leadDays: 2),
        TaskItem(title: "Orphan", domainID: UUID()),
      ], domains: [domain])
    XCTAssertEqual(try store.restoreBackup(backup), 2)
    XCTAssertEqual(store.domains.map(\.id), [domain.id])
    XCTAssertEqual(store.items.first { $0.title == "Linked" }?.domainID, domain.id)
    XCTAssertEqual(store.items.first { $0.title == "Linked" }?.nextAction, "Appeler")
    XCTAssertNil(store.items.first { $0.title == "Orphan" }?.domainID)
    let exported = try TaskBackup.decode(store.exportBackup())
    XCTAssertEqual(exported.domains.map(\.id), [domain.id])
    XCTAssertEqual(try store.restoreBackup(backup), 0)
  }

  func testCompletingAPriorityRoutineFulfilsItsPriorityUnlessUndone() throws {
    let (store, _) = try makeStore()
    let routine = try store.add(
      TaskDraft(title: "Courses", recurrence: Recurrence(interval: 1, unit: .week)))
    let others = try (1...3).map { try store.add(TaskDraft(title: "P\($0)")) }
    try store.setPriority(id: routine, true)
    for id in others.prefix(2) { try store.setPriority(id: id, true) }
    let done = try XCTUnwrap(store.items.first { $0.id == routine })
    let undo = try XCTUnwrap(try store.complete(id: done.id, expectedCycle: done.cycleToken))
    // Done for the week: the slot is free and the routine returns without a hidden star.
    XCTAssertNil(store.items.first { $0.id == routine }?.priorityWeek)
    try store.setPriority(id: others[2], true)
    try store.setPriority(id: others[2], false)
    // Undoing the completion brings the star back while a slot is free.
    try store.undoCompletion(undo)
    XCTAssertTrue(
      try XCTUnwrap(store.items.first { $0.id == routine }).isPriority(
        at: .now, calendar: .current))
  }

  func testImportingABackupCannotCreateAFourthPriority() throws {
    let (store, _) = try makeStore()
    let ids = try (1...2).map { try store.add(TaskDraft(title: "P\($0)")) }
    for id in ids { try store.setPriority(id: id, true) }
    let backup = try TaskBackup(
      items: (1...3).map { TaskItem(title: "Imported \($0)", priorityWeek: .now) },
      domains: [])
    XCTAssertEqual(try store.restoreBackup(backup), 3)
    XCTAssertEqual(store.items.filter { $0.isPriority(at: .now, calendar: .current) }.count, 3)
    XCTAssertEqual(store.items.count, 5)
  }

  func testTurningACompletedPriorityIntoARoutineRespectsTheLimit() throws {
    let (store, _) = try makeStore()
    let start = Date.now.addingTimeInterval(-3 * 86_400)
    let ids = try (1...4).map { try store.add(TaskDraft(title: "P\($0)")) }
    try store.setPriority(id: ids[0], true)
    let first = try XCTUnwrap(store.items.first { $0.id == ids[0] })
    try store.complete(id: first.id, expectedCycle: first.cycleToken, at: start)
    for id in ids.dropFirst() { try store.setPriority(id: id, true) }
    // Daily from a completion three days ago: the task is active again.
    let completed = try XCTUnwrap(store.items.first { $0.id == ids[0] })
    var draft = TaskDraft(item: completed)
    draft.recurrence = Recurrence(interval: 1, unit: .day)
    try store.edit(original: completed, draft: draft)
    let slots = store.items.filter { TaskStore.holdsPrioritySlot($0, at: .now) }
    XCTAssertEqual(slots.count, 3)
  }
}
