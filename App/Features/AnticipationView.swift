import SwiftUI
import TaskomaticCore

/// Everything that still matters, grouped by how soon it needs attention. Unlike the task
/// list, it shows preparation windows, upcoming routines, ideas and calendar events.
struct AnticipationView: View {
  @Environment(TaskStore.self) private var store
  @Environment(AppSettings.self) private var settings
  @Environment(AppRuntime.self) private var runtime
  @State private var editor: EditorPresentation?
  @State private var nextActionItem: TaskItem?
  @State private var showUndated = false

  private var text: AppStrings { settings.strings }

  var body: some View {
    TimelineView(.periodic(from: .now, by: 60)) { timeline in
      let now = timeline.date
      let entries = Anticipation.entries(for: store.items, now: now, calendar: .current)
      let events = settings.calendarEnabled ? runtime.calendar.events : []
      List {
        Section {
          VStack(alignment: .leading, spacing: 12) {
            Text(text("anticipation.subtitle")).font(.subheadline)
              .foregroundStyle(Theme.secondary)
            legend
          }
          .padding(.horizontal, 4).padding(.bottom, 4)
          .plainListRow()
        }
        ForEach(Horizon.allCases, id: \.self) { horizon in
          let group = entries.filter { $0.horizon == horizon }
          let groupEvents = events.filter { Self.horizon(of: $0.start, now: now) == horizon }
          if horizon == .unscheduled {
            if !group.isEmpty { undatedSection(group, now: now) }
          } else if !group.isEmpty || !groupEvents.isEmpty {
            Section {
              ForEach(groupEvents) { EventRow(event: $0, strings: text, now: now) }
              ForEach(group) { entry in entryRow(entry, now: now) }
            } header: {
              HStack {
                SectionCaption(title: text.horizon(horizon))
                Spacer()
                Text("\(group.count + groupEvents.count)").font(.caption.weight(.medium))
                  .foregroundStyle(Theme.secondary)
              }
            }
          }
        }
        if entries.isEmpty && events.isEmpty {
          Section {
            Text(text("anticipation.empty")).font(.subheadline).foregroundStyle(Theme.secondary)
              .frame(maxWidth: .infinity).padding(.vertical, 40).plainListRow()
          }
        }
        if !settings.calendarEnabled {
          Section { CalendarPrompt().plainListRow() }
        }
      }
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
      .contentMargins(.horizontal, Theme.pagePadding, for: .scrollContent)
      .background(Theme.listCanvas)
    }
    .navigationTitle(text("anticipation.title"))
    .sheet(item: $editor) { TaskEditorView(item: $0.item) }
    .nextActionPrompt($nextActionItem, strings: text)
    .task { if settings.calendarEnabled { runtime.calendar.load() } }
  }

  static func horizon(of date: Date, now: Date) -> Horizon {
    let calendar = Calendar.current
    let days =
      calendar.dateComponents(
        [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
      ).day ?? 0
    return days <= 0 ? .today : days <= 7 ? .week : days <= 14 ? .fortnight : .later
  }

  private var legend: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 6) {
        KindBadge(kind: .todo, strings: text)
        KindBadge(kind: .prepare, strings: text)
        KindBadge(kind: .routine, strings: text)
        KindBadge(kind: .idea, strings: text)
      }
    }
    .scrollClipDisabled()
    .accessibilityHidden(true)
  }

  private func undatedSection(_ group: [AttentionEntry], now: Date) -> some View {
    Section {
      Button {
        showUndated.toggle()
      } label: {
        HStack {
          SectionCaption(title: text.horizon(.unscheduled))
          Text("\(group.count)").font(.caption.weight(.medium)).foregroundStyle(Theme.secondary)
          Spacer()
          Image(systemName: showUndated ? "chevron.up" : "chevron.down")
            .font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .plainListRow()
      .accessibilityIdentifier("toggleUndated")
      if showUndated {
        ForEach(group) { entry in entryRow(entry, now: now) }
      }
    }
  }

  private func entryRow(_ entry: AttentionEntry, now: Date) -> some View {
    AttentionRow(
      entry: entry, strings: text, now: now,
      domain: store.domains.first { $0.id == entry.item.domainID }
    ) {
      editor = EditorPresentation(item: entry.item)
    }
    .listRowInsets(EdgeInsets())
    .listRowSeparatorTint(Theme.line)
    .taskContextMenu(entry.item, strings: text) {
      nextActionItem = entry.item
    } edit: {
      editor = EditorPresentation(item: entry.item)
    }
  }
}

struct AttentionRow: View {
  let entry: AttentionEntry
  let strings: AppStrings
  let now: Date
  var domain: Domain? = nil
  let open: () -> Void

  var body: some View {
    let style = KindStyle(entry.kind)
    Button(action: open) {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: style.symbol).font(.system(size: 17, weight: .medium))
          .foregroundStyle(style.color)
          .frame(width: 32, height: 32)
          .background(style.color.opacity(0.12), in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text(entry.item.title).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
            .multilineTextAlignment(.leading)
          if !entry.item.nextAction.isEmpty {
            MetaLabel(text: entry.item.nextAction, symbol: "arrow.turn.down.right")
              .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.8)).lineLimit(2)
          } else if !entry.item.note.isEmpty {
            Text(entry.item.note).font(.subheadline).foregroundStyle(Theme.secondary)
              .lineLimit(2)
          }
          HStack(spacing: 10) {
            KindBadge(kind: entry.kind, strings: strings)
            if let detail { Text(detail).lineLimit(1) }
            if let domain { MetaLabel(text: domain.name, symbol: domain.symbol).lineLimit(1) }
          }
          .font(.caption).foregroundStyle(Theme.secondary)
        }
        Spacer(minLength: 0)
      }
      .padding(.vertical, 12).padding(.horizontal, 8)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("attention.\(entry.item.title)")
  }

  private var detail: String? {
    switch entry.kind {
    case .prepare, .todo:
      return entry.date.map { strings.dueDate($0, now: now) }
    case .routine:
      guard let date = entry.date else { return nil }
      return Calendar.current.isDate(date, inSameDayAs: now)
        ? strings("routine.now") : strings("routine.next", strings.dueDate(date, now: now))
    case .idea:
      return nil
    }
  }
}

struct EventRow: View {
  let event: CalendarService.Event
  let strings: AppStrings
  let now: Date

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: "calendar").font(.system(size: 16, weight: .medium))
        .foregroundStyle(Theme.secondary)
        .frame(width: 32, height: 32)
        .background(Theme.raised, in: Circle())
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text(event.title).font(.body).foregroundStyle(Theme.ink)
        Text(
          event.isAllDay
            ? strings.dueDate(event.start, now: now)
            : "\(strings.dueDate(event.start, now: now)) · \(event.start.formatted(.dateTime.hour().minute().locale(strings.locale)))"
        )
        .font(.caption).foregroundStyle(Theme.secondary)
      }
      Spacer(minLength: 0)
    }
    .padding(.vertical, 10).padding(.horizontal, 8)
    .listRowInsets(EdgeInsets())
    .listRowSeparatorTint(Theme.line)
    .accessibilityElement(children: .combine)
  }
}

/// Invites the user to show calendar events; access is requested only on tap.
struct CalendarPrompt: View {
  @Environment(AppSettings.self) private var settings
  @Environment(AppRuntime.self) private var runtime

  var body: some View {
    let text = settings.strings
    HStack(alignment: .top, spacing: 12) {
      FormIcon(symbol: "calendar.badge.plus")
      VStack(alignment: .leading, spacing: 8) {
        Text(text("calendar.prompt.title")).font(.subheadline.weight(.semibold))
        Text(text("calendar.prompt.body")).font(.footnote).foregroundStyle(Theme.secondary)
        Button(text("calendar.prompt.action")) {
          Task {
            settings.calendarEnabled = await runtime.calendar.requestAccess()
            runtime.calendar.load()
          }
        }
        .font(.subheadline.weight(.semibold))
        .accessibilityIdentifier("enableCalendar")
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Theme.raised, in: Theme.card(20))
  }
}
