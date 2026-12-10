import Foundation
import Observation
import SwiftUI
import TaskomaticCore

enum AppLanguage: String, CaseIterable, Identifiable {
  case system, en, fr
  var id: String { rawValue }
}

enum AppAppearance: String, CaseIterable, Identifiable {
  case system, light, dark
  var id: String { rawValue }
  var colorScheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}

@MainActor @Observable
final class AppSettings {
  private let defaults: UserDefaults
  var language: AppLanguage { didSet { defaults.set(language.rawValue, forKey: "language") } }
  var appearance: AppAppearance {
    didSet { defaults.set(appearance.rawValue, forKey: "appearance") }
  }
  var remindersEnabled: Bool {
    didSet { defaults.set(remindersEnabled, forKey: "remindersEnabled") }
  }
  var reminderHour: Int { didSet { defaults.set(reminderHour, forKey: "reminderHour") } }
  var reminderMinute: Int { didSet { defaults.set(reminderMinute, forKey: "reminderMinute") } }
  var weekdays: Set<Int> { didSet { defaults.set(Array(weekdays), forKey: "weekdays") } }
  var reminderPromptDismissed: Bool {
    didSet { defaults.set(reminderPromptDismissed, forKey: "reminderPromptDismissed") }
  }
  var lastExportAt: Date? { didSet { defaults.set(lastExportAt, forKey: "lastExportAt") } }
  /// Default domains are suggested once per device, so deleting one does not bring it back.
  var domainsSeeded: Bool { didSet { defaults.set(domainsSeeded, forKey: "domainsSeeded") } }
  var reviewReminder: Bool { didSet { defaults.set(reviewReminder, forKey: "reviewReminder") } }
  var reviewWeekday: Int { didSet { defaults.set(reviewWeekday, forKey: "reviewWeekday") } }
  var reviewHour: Int { didSet { defaults.set(reviewHour, forKey: "reviewHour") } }
  var reviewMinute: Int { didSet { defaults.set(reviewMinute, forKey: "reviewMinute") } }
  var inboxReminder: Bool { didSet { defaults.set(inboxReminder, forKey: "inboxReminder") } }
  var prioritiesReminder: Bool {
    didSet { defaults.set(prioritiesReminder, forKey: "prioritiesReminder") }
  }
  var dueReminders: Bool { didSet { defaults.set(dueReminders, forKey: "dueReminders") } }
  /// Opt-in: upcoming calendar events in the weekly review and the anticipation view.
  var calendarEnabled: Bool {
    didSet { defaults.set(calendarEnabled, forKey: "calendarEnabled") }
  }
  /// Weekly review progress for the week containing `reviewWeek`.
  var reviewWeek: Date? { didSet { defaults.set(reviewWeek, forKey: "reviewWeek") } }
  var reviewSteps: Set<Int> {
    didSet { defaults.set(Array(reviewSteps), forKey: "reviewSteps") }
  }
  var reviewCompletedAt: Date? {
    didSet { defaults.set(reviewCompletedAt, forKey: "reviewCompletedAt") }
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    language = AppLanguage(rawValue: defaults.string(forKey: "language") ?? "system") ?? .system
    appearance =
      AppAppearance(rawValue: defaults.string(forKey: "appearance") ?? "system") ?? .system
    remindersEnabled = defaults.bool(forKey: "remindersEnabled")
    reminderHour = defaults.object(forKey: "reminderHour") as? Int ?? 9
    reminderMinute = defaults.integer(forKey: "reminderMinute")
    weekdays = Set(defaults.array(forKey: "weekdays") as? [Int] ?? Array(1...7))
    reminderPromptDismissed = defaults.bool(forKey: "reminderPromptDismissed")
    lastExportAt = defaults.object(forKey: "lastExportAt") as? Date
    domainsSeeded = defaults.bool(forKey: "domainsSeeded")
    // New reminders follow the existing reminder choice until changed: someone who turned
    // reminders off does not start receiving new notifications after the update.
    let remindersOn = defaults.bool(forKey: "remindersEnabled")
    reviewReminder = defaults.object(forKey: "reviewReminder") as? Bool ?? remindersOn
    reviewWeekday = defaults.object(forKey: "reviewWeekday") as? Int ?? 1
    reviewHour = defaults.object(forKey: "reviewHour") as? Int ?? 18
    reviewMinute = defaults.integer(forKey: "reviewMinute")
    inboxReminder = defaults.bool(forKey: "inboxReminder")
    prioritiesReminder = defaults.bool(forKey: "prioritiesReminder")
    dueReminders = defaults.object(forKey: "dueReminders") as? Bool ?? remindersOn
    calendarEnabled = defaults.bool(forKey: "calendarEnabled")
    reviewWeek = defaults.object(forKey: "reviewWeek") as? Date
    reviewSteps = Set(defaults.array(forKey: "reviewSteps") as? [Int] ?? [])
    reviewCompletedAt = defaults.object(forKey: "reviewCompletedAt") as? Date
    // Persist the derived first values so they no longer change with the daily reminder.
    defaults.set(reviewReminder, forKey: "reviewReminder")
    defaults.set(dueReminders, forKey: "dueReminders")
  }

  var noticePreferences: NoticePreferences {
    NoticePreferences(
      hour: reminderHour, minute: reminderMinute, review: reviewReminder,
      reviewWeekday: reviewWeekday, reviewHour: reviewHour, reviewMinute: reviewMinute,
      inbox: inboxReminder, priorities: prioritiesReminder, dueReminders: dueReminders)
  }

  var reviewTime: Date {
    get {
      Calendar.current.date(bySettingHour: reviewHour, minute: reviewMinute, second: 0, of: .now)
        ?? .now
    }
    set {
      let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
      reviewHour = parts.hour ?? 18
      reviewMinute = parts.minute ?? 0
    }
  }

  /// Steps already visited in this week's review; earlier weeks start fresh.
  func reviewProgress(at date: Date = .now) -> Set<Int> {
    guard let reviewWeek,
      PlanningWeek.same(reviewWeek, date, calendar: .current)
    else { return [] }
    return reviewSteps
  }

  func recordReviewStep(_ step: Int, at date: Date = .now) {
    var steps = reviewProgress(at: date)
    steps.insert(step)
    reviewWeek = date
    reviewSteps = steps
  }

  func reviewDoneThisWeek(at date: Date = .now) -> Bool {
    guard let reviewCompletedAt else { return false }
    return PlanningWeek.same(reviewCompletedAt, date, calendar: .current)
  }

  var strings: AppStrings { AppStrings(language: language) }

  var reminderTime: Date {
    get {
      Calendar.current.date(
        bySettingHour: reminderHour, minute: reminderMinute, second: 0, of: .now) ?? .now
    }
    set {
      let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
      reminderHour = parts.hour ?? 9
      reminderMinute = parts.minute ?? 0
    }
  }
}
