import SwiftUI
import TaskomaticCore

/// Distinguishes what to do, what to prepare, routines and ideas with one icon and color.
struct KindStyle {
  let symbol: String
  let color: Color

  init(_ kind: AttentionEntry.Kind) {
    switch kind {
    case .todo: (symbol, color) = ("circle", Theme.accent)
    case .prepare: (symbol, color) = ("hourglass", Theme.prepare)
    case .routine: (symbol, color) = ("repeat", Theme.routine)
    case .idea: (symbol, color) = ("lightbulb", Theme.idea)
    }
  }
}

struct KindBadge: View {
  let kind: AttentionEntry.Kind
  let strings: AppStrings

  var body: some View {
    let style = KindStyle(kind)
    Label(strings.kind(kind), systemImage: style.symbol)
      .font(.caption2.weight(.semibold))
      .foregroundStyle(style.color)
      .padding(.horizontal, 7).padding(.vertical, 3)
      .background(style.color.opacity(0.12), in: Capsule())
  }
}

/// A domain symbol on a soft square, sized for rows and headers.
struct DomainIcon: View {
  let symbol: String
  var size: CGFloat = 36

  var body: some View {
    Image(systemName: symbol)
      .font(.system(size: size * 0.42, weight: .medium))
      .foregroundStyle(Theme.accent)
      .frame(width: size, height: size)
      .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
      .accessibilityHidden(true)
  }
}

/// A rounded icon tile used in forms, matching the recurrence row of the editor.
struct FormIcon: View {
  let symbol: String
  var tint: Color = Theme.accent

  var body: some View {
    Image(systemName: symbol).foregroundStyle(tint)
      .frame(width: 36, height: 36)
      .background(tint.opacity(0.14), in: Theme.card(Theme.corner - 16))
      .accessibilityHidden(true)
  }
}

/// A selectable capsule, used for domain filters and review choices.
struct FilterChip: View {
  let title: String
  var symbol: String? = nil
  var count: Int? = nil
  let selected: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        if let symbol { Image(systemName: symbol).font(.caption.weight(.semibold)) }
        Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
        if let count, count > 0 {
          Text("\(count)").font(.caption.weight(.semibold)).monospacedDigit()
            .foregroundStyle(selected ? Theme.onAccent.opacity(0.85) : Theme.secondary)
        }
      }
      .foregroundStyle(selected ? Theme.onAccent : Theme.ink)
      .padding(.horizontal, 14)
      .frame(minHeight: 36)
      .background(selected ? Theme.accent : Theme.raised, in: Capsule())
      .contentShape(Capsule())
      .frame(minHeight: 44)
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// A compact dashboard tile on the home screen.
struct DashboardTile: View {
  let title: String
  let value: String
  let detail: String
  let symbol: String
  var tint: Color = Theme.accent
  var highlighted = false

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(tint)
          .accessibilityHidden(true)
        Spacer()
        Text(value).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
        Text(detail).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
          .multilineTextAlignment(.leading)
      }
    }
    .padding(12)
    .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
    .background(highlighted ? tint.opacity(0.1) : Theme.raised, in: Theme.card(20))
    .contentShape(Theme.card(20))
    .accessibilityElement(children: .combine)
  }
}

/// Symbols offered when creating or editing a domain.
enum DomainSymbols {
  static let all = [
    "house", "heart", "doc.text", "eurosign.circle", "person", "leaf", "briefcase", "car",
    "cart", "fork.knife", "figure.run", "cross.case", "graduationcap", "book", "pawprint",
    "airplane", "gift", "wrench.and.screwdriver", "sparkles", "person.2", "music.note",
    "camera", "laptopcomputer", "sun.max",
  ]
}

/// A compact icon and text pair for row metadata, tighter than the default `Label`.
struct MetaLabel: View {
  let text: String
  let symbol: String

  var body: some View {
    HStack(spacing: 4) {
      Image(systemName: symbol).imageScale(.small).accessibilityHidden(true)
      Text(text)
    }
  }
}
