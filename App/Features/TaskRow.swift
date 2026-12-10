import SwiftUI
import TaskomaticCore

struct TaskRow: View {
  let item: TaskItem
  let state: State
  let strings: AppStrings
  var domain: Domain? = nil
  var now: Date = .now
  let toggle: () -> Void
  let edit: () -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  enum State { case active, waiting, completed }

  private var isPriority: Bool { state == .active && item.isPriority(at: now, calendar: .current) }

  var body: some View {
    HStack(alignment: .top, spacing: 4) {
      Button(action: toggle) {
        Image(
          systemName: state == .completed
            ? "checkmark.circle.fill" : state == .waiting ? "arrow.clockwise.circle" : "circle"
        )
        .font(.system(size: 24, weight: .light))
        .foregroundStyle(
          state == .completed
            ? Theme.accent : state == .waiting ? Theme.secondary : Theme.secondary.opacity(0.65)
        )
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(strings(state == .active ? "row.complete" : "row.restore", item.title))
      .accessibilityIdentifier("\(state == .active ? "complete" : "restore").\(item.title)")

      Button(action: edit) {
        VStack(alignment: .leading, spacing: 6) {
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            if isPriority {
              Image(systemName: "star.fill").font(.caption).foregroundStyle(Theme.prepare)
                .accessibilityLabel(strings("priority.label"))
            }
            Text(item.title)
              .font(.body.weight(.medium))
              .foregroundStyle(state == .completed ? Theme.secondary : Theme.ink)
              .strikethrough(state == .completed, color: Theme.secondary.opacity(0.5))
              .frame(maxWidth: .infinity, alignment: .leading)
              .multilineTextAlignment(.leading)
          }
          if !item.nextAction.isEmpty && state != .completed {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
              Image(systemName: "arrow.turn.down.right").imageScale(.small)
              Text(item.nextAction).multilineTextAlignment(.leading)
            }
            .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.8))
            .lineLimit(2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(strings("nextAction.accessibility", item.nextAction))
          }
          if !item.note.isEmpty {
            Text(item.note).font(.subheadline).foregroundStyle(Theme.secondary)
              .lineLimit(item.nextAction.isEmpty ? 2 : 1).multilineTextAlignment(.leading)
          }
          if hasMeta {
            metaLayout {
              if let recurrence = item.recurrence {
                MetaLabel(
                  text: state == .waiting
                    ? item.nextActivation(calendar: .current).map { strings.returnDate($0) }
                      ?? strings.recurrence(recurrence)
                    : strings.recurrence(recurrence),
                  symbol: "repeat")
                .foregroundStyle(state == .waiting ? Theme.secondary : Theme.routine)
              }
              if let due = item.dueDay(calendar: .current), state != .completed {
                MetaLabel(
                  text: preparing
                    ? strings("row.prepare", strings.dueDate(due, now: now))
                    : strings.dueDate(due, now: now),
                  symbol: preparing ? "hourglass" : "calendar")
                .foregroundStyle(preparing ? Theme.prepare : Theme.secondary)
              }
              if let domain {
                MetaLabel(text: domain.name, symbol: domain.symbol)
                  .foregroundStyle(Theme.secondary)
              }
            }
            .font(.caption.weight(.medium))
            .lineLimit(1)
          }
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("taskTitle.\(item.title)")
      .accessibilityHint(strings("editor.edit"))
      .accessibilityValue(
        strings(
          state == .active
            ? "accessibility.active"
            : state == .waiting ? "accessibility.waiting" : "accessibility.completed"))
    }
    .padding(.vertical, 7)
    .padding(.leading, 7)
    .padding(.trailing, 20)
  }

  private var hasMeta: Bool {
    item.recurrence != nil || (item.dueDate != nil && state != .completed) || domain != nil
  }

  /// True while the preparation window of a dated task is open.
  private var preparing: Bool {
    guard let due = item.dueDay(calendar: .current),
      let start = item.prepareFrom(calendar: .current)
    else {
      return false
    }
    let today = Calendar.current.startOfDay(for: now)
    return today >= start && today < due
  }

  private func metaLayout<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(spacing: 12))
    return layout { content() }
  }
}
