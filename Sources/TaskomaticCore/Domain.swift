import Foundation

/// An area of responsibility tasks can belong to.
public struct Domain: Identifiable, Codable, Equatable, Sendable {
  public static let reviewInterval = 14

  public let id: UUID
  public var name: String
  public var symbol: String
  public var sortIndex: Int
  public let createdAt: Date
  public var lastReviewedAt: Date?

  public init(
    id: UUID = UUID(), name: String, symbol: String, sortIndex: Int = 0, createdAt: Date = .now,
    lastReviewedAt: Date? = nil
  ) {
    self.id = id
    self.name = name
    self.symbol = symbol
    self.sortIndex = sortIndex
    self.createdAt = createdAt
    self.lastReviewedAt = lastReviewedAt
  }

  /// True when the domain was never examined or not during the last two weeks.
  public func needsReview(at date: Date, calendar: Calendar) -> Bool {
    guard let lastReviewedAt else { return true }
    let days =
      calendar.dateComponents(
        [.day], from: calendar.startOfDay(for: lastReviewedAt), to: calendar.startOfDay(for: date)
      ).day ?? 0
    return days >= Self.reviewInterval
  }

  /// Suggested starting domains. Stable identifiers let two devices seed them without duplicates.
  public static let defaults: [(id: UUID, key: String, symbol: String)] = [
    (UUID(uuidString: "7A5C0D01-0000-4000-8000-000000000001")!, "home", "house"),
    (UUID(uuidString: "7A5C0D01-0000-4000-8000-000000000002")!, "couple", "heart"),
    (UUID(uuidString: "7A5C0D01-0000-4000-8000-000000000003")!, "admin", "doc.text"),
    (UUID(uuidString: "7A5C0D01-0000-4000-8000-000000000004")!, "finances", "eurosign.circle"),
    (UUID(uuidString: "7A5C0D01-0000-4000-8000-000000000005")!, "personal", "person"),
    (UUID(uuidString: "7A5C0D01-0000-4000-8000-000000000006")!, "health", "leaf"),
  ]
}
