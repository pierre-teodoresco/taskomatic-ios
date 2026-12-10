import Foundation
import TaskomaticCore

struct AppStrings: Sendable {
  let language: AppLanguage

  var code: String {
    switch language {
    case .en: "en"
    case .fr: "fr"
    case .system: Bundle.main.preferredLocalizations.first ?? "en"
    }
  }

  var locale: Locale { Locale(identifier: code) }

  func callAsFunction(_ key: String, _ arguments: CVarArg...) -> String {
    let bundle =
      Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    let value = bundle.localizedString(forKey: key, value: key, table: nil)
    return arguments.isEmpty ? value : String(format: value, locale: locale, arguments: arguments)
  }

  func recurrence(_ recurrence: Recurrence) -> String {
    let suffix = recurrence.interval == 1 ? "one" : "many"
    return self("repeat.\(recurrence.unit.rawValue).\(suffix)", recurrence.interval)
  }

  func returnDate(_ date: Date, now: Date = .now) -> String {
    let calendar = Calendar.current
    let days =
      calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day ?? 0
    if days == 1 { return self("returns.tomorrow") }
    if days < 7 { return self("returns.days", max(0, days)) }
    return self("returns.date", date.formatted(.dateTime.day().month(.abbreviated).locale(locale)))
  }

  /// A due date relative to today, without blame: "Today", "In 3 days", "Since 3 Dec".
  func dueDate(_ date: Date, now: Date = .now) -> String {
    let calendar = Calendar.current
    let days =
      calendar.dateComponents(
        [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
      ).day ?? 0
    let short = date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    switch days {
    case ..<0: return self("due.since", short)
    case 0: return self("due.today")
    case 1: return self("due.tomorrow")
    case 2...13: return self("due.days", days)
    default: return self("due.date", short)
    }
  }

  func lead(_ days: Int) -> String {
    switch days {
    case 0: self("lead.none")
    case 1: self("lead.day")
    case 7: self("lead.week")
    case 14: self("lead.twoWeeks")
    case 30: self("lead.month")
    default: self("lead.days", days)
    }
  }

  func horizon(_ horizon: Horizon) -> String {
    switch horizon {
    case .today: self("horizon.today")
    case .week: self("horizon.week")
    case .fortnight: self("horizon.fortnight")
    case .later: self("horizon.later")
    case .unscheduled: self("horizon.none")
    }
  }

  func kind(_ kind: AttentionEntry.Kind) -> String {
    switch kind {
    case .todo: self("kind.todo")
    case .prepare: self("kind.prepare")
    case .routine: self("kind.routine")
    case .idea: self("kind.idea")
    }
  }

  func count(_ key: String, _ value: Int) -> String {
    self(value == 1 ? "\(key).one" : "\(key).many", value)
  }
}
