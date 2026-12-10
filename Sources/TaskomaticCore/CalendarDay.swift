import Foundation

/// A calendar day independent of time zones, stored as noon UTC of that day, so a due date
/// set in Paris is the same day in New York or on another synced device.
public enum CalendarDay {
  private static let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
  }()

  /// The stored value for the local day containing `date`.
  public static func stored(_ date: Date, calendar: Calendar) -> Date {
    var parts = calendar.dateComponents([.year, .month, .day], from: date)
    parts.hour = 12
    return utc.date(from: parts) ?? date
  }

  /// The start of the stored day in `calendar`'s time zone.
  public static func local(_ stored: Date, calendar: Calendar) -> Date {
    let parts = utc.dateComponents([.year, .month, .day], from: stored)
    return calendar.date(from: parts).map(calendar.startOfDay) ?? calendar.startOfDay(for: stored)
  }
}

/// Weeks as planned: the last day of a calendar week (Sunday where weeks start on Monday)
/// already belongs to the coming week, so a weekend review plans the next one.
public enum PlanningWeek {
  public static func same(_ lhs: Date, _ rhs: Date, calendar: Calendar) -> Bool {
    func shifted(_ date: Date) -> Date { calendar.date(byAdding: .day, value: 1, to: date) ?? date }
    return calendar.isDate(shifted(lhs), equalTo: shifted(rhs), toGranularity: .weekOfYear)
  }
}
