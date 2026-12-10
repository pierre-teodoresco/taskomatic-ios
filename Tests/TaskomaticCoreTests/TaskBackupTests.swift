import Foundation
import TaskomaticCore
import Testing

struct TaskBackupTests {
  @Test func backupLimitsRejectOversizedDocumentsAndTaskCollections() throws {
    #expect(throws: TaskBackup.BackupError.tooLarge) {
      try TaskBackup.decode(Data(repeating: 32, count: TaskBackup.maximumFileSize + 1))
    }
    #expect(throws: TaskBackup.BackupError.tooLarge) {
      try TaskBackup(items: (0...10_000).map { TaskItem(title: "Task \($0)") })
    }
  }

  @Test func malformedOrIncompatibleBackupIsRejectedInFull() throws {
    let backup = try TaskBackup(items: [TaskItem(title: "Valid")])
    let data = try backup.encoded()
    let original = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var cases: [[String: Any]] = []
    var wrongFormat = original
    wrongFormat["format"] = "another.app"
    cases.append(wrongFormat)
    var future = original
    future["version"] = 3
    cases.append(future)
    let records = try #require(original["items"] as? [[String: Any]])
    var duplicate = original
    duplicate["items"] = records + records
    cases.append(duplicate)
    for invalidField in [
      ["title": " \n "],
      ["recurrence": ["interval": 0, "unit": "week"]],
      ["recurrence": ["interval": 100, "unit": "month"]],
      ["recurrence": ["interval": 1, "unit": "year"]],
      ["createdAt": 1e100],
      ["leadDays": 400],
    ] as [[String: Any]] {
      var invalid = records[0]
      invalid["id"] = UUID().uuidString
      invalid.merge(invalidField) { _, new in new }
      var document = original
      document["items"] = records + [invalid]
      cases.append(document)
    }
    for document in cases {
      let invalidData = try JSONSerialization.data(withJSONObject: document)
      #expect(throws: (any Error).self) { try TaskBackup.decode(invalidData) }
    }
  }

  @Test func backupPreservesEveryTaskStateAndUnicodeContent() throws {
    let created = Date(timeIntervalSince1970: 1_780_000_000)
    let completed = Date(timeIntervalSince1970: 1_780_100_000)
    let items = [
      TaskItem(title: "Acheter du café ☕️", note: "Grains\nDécaféiné", createdAt: created),
      TaskItem(title: "Réservation", createdAt: created, completedAt: completed),
      TaskItem(
        title: "Arroser", createdAt: created, completedAt: completed,
        recurrence: Recurrence(interval: 2, unit: .week)),
    ]
    let backup = try TaskBackup(items: items, createdAt: completed)
    let restored = try TaskBackup.decode(backup.encoded())
    #expect(restored.items == items)
    #expect(restored.createdAt == completed)
  }

  @Test func backupKeepsDomainsAndAnticipationFields() throws {
    let created = Date(timeIntervalSince1970: 1_780_000_000)
    let domain = Domain(name: "Maison", symbol: "house", sortIndex: 0, createdAt: created)
    var task = TaskItem(
      title: "Week-end à deux", createdAt: created, domainID: domain.id,
      nextAction: "Comparer trois destinations", dueDate: created.addingTimeInterval(86_400 * 20),
      leadDays: 14)
    task.priorityWeek = created
    let idea = TaskItem(title: "Repeindre", createdAt: created, isInbox: true)
    let backup = try TaskBackup(items: [task, idea], domains: [domain], createdAt: created)
    let restored = try TaskBackup.decode(backup.encoded())
    #expect(restored.items == [task, idea])
    #expect(restored.domains == [domain])
  }

  @Test func versionOneBackupsStillRestoreWithEmptyNewFields() throws {
    let json = """
      {"format":"com.pierreteodoresco.taskomatic.backup","version":1,"createdAt":1780000000000,
       "items":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Café","note":"",
       "createdAt":1780000000000,"cycleID":"7F9619FF-8B86-D011-B42D-00C04FC964FF"}]}
      """
    let backup = try TaskBackup.decode(Data(json.utf8))
    let item = try #require(backup.items.first)
    #expect(item.title == "Café")
    #expect(item.domainID == nil && item.dueDate == nil && !item.isInbox)
    #expect(item.nextAction.isEmpty && item.leadDays == 0)
    #expect(backup.domains.isEmpty)
  }
}
