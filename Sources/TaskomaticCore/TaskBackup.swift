import Foundation

/// A portable snapshot of all task states. Notification permissions stay on the device.
public struct TaskBackup: Sendable {
  public static let maximumFileSize = 10 * 1_024 * 1_024
  public static let currentVersion = 2
  public let items: [TaskItem]
  public let domains: [Domain]
  public let createdAt: Date

  public init(items: [TaskItem], domains: [Domain] = [], createdAt: Date = .now) throws {
    guard items.count <= 10_000, domains.count <= 1_000 else { throw BackupError.tooLarge }
    guard Self.validDate(createdAt), Set(items.map(\.id)).count == items.count,
      Set(domains.map(\.id)).count == domains.count,
      items.allSatisfy({ item in
        !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          && Self.validDate(item.createdAt)
          && (item.completedAt.map(Self.validDate) ?? true)
          && (item.dueDate.map(Self.validDate) ?? true)
          && (item.priorityWeek.map(Self.validDate) ?? true)
          && (0...TaskItem.maximumLeadDays).contains(item.leadDays)
          && (item.recurrence.map { (1...99).contains($0.interval) } ?? true)
      }),
      domains.allSatisfy({ domain in
        !domain.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          && Self.validDate(domain.createdAt)
          && (domain.lastReviewedAt.map(Self.validDate) ?? true)
      })
    else { throw BackupError.invalidFile }
    self.items = items
    self.domains = domains
    self.createdAt = createdAt
  }

  public func encoded() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .millisecondsSince1970
    let data = try encoder.encode(Envelope(createdAt: createdAt, items: items, domains: domains))
    guard data.count <= Self.maximumFileSize else { throw BackupError.tooLarge }
    return data
  }

  public static func decode(_ data: Data) throws -> TaskBackup {
    guard data.count <= maximumFileSize else { throw BackupError.tooLarge }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .millisecondsSince1970
    let envelope = try decoder.decode(Envelope.self, from: data)
    guard envelope.format == "com.pierreteodoresco.taskomatic.backup" else {
      throw BackupError.invalidFile
    }
    guard (1...currentVersion).contains(envelope.version) else {
      throw BackupError.unsupportedVersion
    }
    return try TaskBackup(
      items: envelope.items, domains: envelope.domains ?? [], createdAt: envelope.createdAt)
  }

  private static func validDate(_ date: Date) -> Bool {
    date.timeIntervalSince1970.isFinite && date >= .distantPast && date <= .distantFuture
  }

  public enum BackupError: Error, Equatable {
    case invalidFile, unsupportedVersion, tooLarge
  }

  private struct Envelope: Codable {
    var format = "com.pierreteodoresco.taskomatic.backup"
    var version = TaskBackup.currentVersion
    let createdAt: Date
    let items: [TaskItem]
    var domains: [Domain]?
  }
}
