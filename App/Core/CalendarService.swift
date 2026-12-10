@preconcurrency import EventKit
import Foundation
import Observation

/// Read-only, opt-in access to upcoming calendar events. Nothing is stored or synced.
@MainActor @Observable
final class CalendarService {
  struct Event: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let isAllDay: Bool
  }

  private let store = EKEventStore()
  private(set) var events: [Event] = []
  private(set) var status: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)

  var hasAccess: Bool { status == .fullAccess }

  func requestAccess() async -> Bool {
    let granted = (try? await store.requestFullAccessToEvents()) ?? false
    status = EKEventStore.authorizationStatus(for: .event)
    return granted
  }

  /// Loads events starting within the next `days` days.
  func load(days: Int = 14, now: Date = .now) {
    status = EKEventStore.authorizationStatus(for: .event)
    guard hasAccess else {
      events = []
      return
    }
    let calendar = Calendar.current
    let start = calendar.startOfDay(for: now)
    guard let end = calendar.date(byAdding: .day, value: days + 1, to: start) else { return }
    let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
    events = store.events(matching: predicate)
      .filter { $0.status != .canceled }
      .sorted { $0.startDate < $1.startDate }
      .prefix(40)
      .map {
        Event(
          id: ($0.eventIdentifier ?? UUID().uuidString) + "\($0.startDate.timeIntervalSince1970)",
          title: $0.title ?? "", start: $0.startDate, isAllDay: $0.isAllDay)
      }
  }
}
