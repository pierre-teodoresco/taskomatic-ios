import Foundation

/// Screens a notification or the home dashboard can open.
enum AppRoute: String, Hashable, Identifiable {
  case anticipation, domains, inbox, review
  var id: String { rawValue }
}
