import SwiftUI
import TaskomaticCore

/// A short, optional weekly review in four steps. Visited steps are remembered for the
/// current week; any step can be skipped and the review closed at any time.
struct WeeklyReviewView: View {
  @Environment(TaskStore.self) private var store
  @Environment(AppSettings.self) private var settings
  @Environment(AppRuntime.self) private var runtime
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var step = 0
  @State private var editor: EditorPresentation?
  @State private var nextActionItem: TaskItem?
  @State private var limitReached = false

  private var text: AppStrings { settings.strings }
  private static let steps = ["review.step1", "review.step2", "review.step3", "review.step4"]

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          header
          switch step {
          case 0: lookAhead
          case 1: responsibilities
          case 2: organize
          default: priorities
          }
        }
        .padding(Theme.pagePadding)
        .padding(.bottom, 24)
      }
      .background(Theme.canvas)
      .navigationTitle(text("review.title"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            dismiss()
          } label: {
            SheetActionLabel(title: text("close"), symbol: "xmark")
          }
          .accessibilityIdentifier("closeReview")
        }
      }
      .floatingBottomBar { navigationBar }
    }
    .tint(Theme.accent)
    .presentationDragIndicator(.visible)
    .sheet(item: $editor) { presentation in
      TaskEditorView(item: presentation.item, domainID: presentation.domainID)
    }
    .nextActionPrompt($nextActionItem, strings: text)
    .storeErrorAlert(strings: text)
    .alert(text("error.title"), isPresented: $limitReached) {
      Button(text("done")) {}
    } message: {
      Text(text("priority.limit"))
    }
    .onAppear {
      let visited = settings.reviewProgress()
      step = settings.reviewDoneThisWeek() ? 0 : min(3, visited.max().map { $0 } ?? 0)
      settings.recordReviewStep(step)
      if settings.calendarEnabled { runtime.calendar.load() }
    }
    .onChange(of: step) { _, value in settings.recordReviewStep(value) }
  }

  private var animation: Animation? { reduceMotion ? nil : .snappy(duration: 0.25) }

  private var header: some View {
    let visited = settings.reviewProgress()
    return VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 6) {
        ForEach(0..<4) { index in
          Button {
            withAnimation(animation) { step = index }
          } label: {
            Capsule()
              .fill(index == step ? Theme.accent : visited.contains(index) ? Theme.accent.opacity(0.35) : Theme.line)
              .frame(height: 6)
              .frame(maxWidth: .infinity, minHeight: 24)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(text(Self.steps[index]))
          .accessibilityAddTraits(index == step ? .isSelected : [])
        }
      }
      Text(text("review.stepCount", step + 1)).font(.caption.weight(.semibold))
        .foregroundStyle(Theme.secondary)
      Text(text(Self.steps[step])).font(.title2.weight(.bold)).foregroundStyle(Theme.ink)
        .accessibilityAddTraits(.isHeader)
      Text(text(Self.steps[step] + ".body")).font(.subheadline).foregroundStyle(Theme.secondary)
    }
  }

  private var navigationBar: some View {
    HStack(spacing: 10) {
      if step > 0 {
        Button {
          withAnimation(animation) { step -= 1 }
        } label: {
          Label(text("review.back"), systemImage: "chevron.left").labelStyle(.iconOnly)
            .frame(width: 30, height: 30)
        }
        .glassButtonStyle()
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .accessibilityIdentifier("reviewBack")
      }
      PrimaryButton(
        title: text(step == 3 ? "review.finish" : "review.next"),
        symbol: step == 3 ? "checkmark" : nil
      ) {
        if step == 3 {
          settings.reviewCompletedAt = .now
          dismiss()
        } else {
          withAnimation(animation) { step += 1 }
        }
      }
      .accessibilityIdentifier("reviewNext")
    }
    .padding(.horizontal, Theme.barPadding).padding(.vertical, 8)
  }

  // MARK: Step 1 — look ahead

  private var lookAhead: some View {
    let now = Date.now
    let entries = Anticipation.entries(for: store.items, now: now, calendar: .current)
      .filter { $0.date != nil && $0.horizon <= .fortnight }
    let preparing = Anticipation.entries(for: store.items, now: now, calendar: .current)
      .filter { $0.kind == .prepare && $0.horizon == .later }
    let events = settings.calendarEnabled ? runtime.calendar.events : []
    return VStack(alignment: .leading, spacing: 16) {
      if !events.isEmpty {
        card(title: text("review.events")) {
          ForEach(events.prefix(12)) { EventRow(event: $0, strings: text, now: now) }
        }
      } else if !settings.calendarEnabled {
        CalendarPrompt()
      }
      card(title: text("review.upcoming")) {
        if entries.isEmpty && preparing.isEmpty {
          emptyLine(text("review.upcoming.empty"))
        }
        ForEach(entries + preparing) { entry in
          AttentionRow(
            entry: entry, strings: text, now: now,
            domain: store.domains.first { $0.id == entry.item.domainID }
          ) {
            editor = EditorPresentation(item: entry.item)
          }
        }
      }
      Text(text("review.step1.tip")).font(.footnote).foregroundStyle(Theme.secondary)
    }
  }

  // MARK: Step 2 — responsibilities

  private var responsibilities: some View {
    let now = Date.now
    return VStack(alignment: .leading, spacing: 12) {
      if store.domains.isEmpty { emptyLine(text("review.domains.empty")) }
      ForEach(store.domains) { domain in
        let linked = store.items.filter { $0.domainID == domain.id && !$0.isInbox }
        let active = TaskOrdering.active(
          linked.filter { $0.isActive(at: now, calendar: .current) }, now: now)
        let reviewed = !domain.needsReview(at: now, calendar: .current)
        VStack(alignment: .leading, spacing: 12) {
          HStack(spacing: 12) {
            DomainIcon(symbol: domain.symbol)
            VStack(alignment: .leading, spacing: 2) {
              Text(domain.name).font(.body.weight(.semibold))
              Text(
                reviewed
                  ? text.count("domain.active", active.count)
                  : text("domain.needsReview") + " · " + text.count("domain.active", active.count)
              )
              .font(.caption).foregroundStyle(reviewed ? Theme.secondary : Theme.prepare)
            }
            Spacer()
          }
          ForEach(active.prefix(3)) { item in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Image(systemName: item.recurrence != nil ? "repeat" : "circle")
                .font(.caption).foregroundStyle(Theme.secondary)
              VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.subheadline)
                if let due = item.dueDay(calendar: .current) {
                  Text(text.dueDate(due, now: now)).font(.caption).foregroundStyle(Theme.secondary)
                }
              }
            }
          }
          if active.count > 3 {
            Text(text("review.more", active.count - 3)).font(.caption)
              .foregroundStyle(Theme.secondary)
          }
          HStack(spacing: 10) {
            Button {
              editor = EditorPresentation(domainID: domain.id)
            } label: {
              Label(text("domain.addTask"), systemImage: "plus").font(.subheadline.weight(.medium))
            }
            .glassButtonStyle()
            .accessibilityIdentifier("reviewAdd.\(domain.name)")
            Button {
              store.perform { try store.markReviewed(domain: domain.id) }
            } label: {
              Label(
                text(reviewed ? "domain.reviewedNow" : "domain.markReviewed"),
                systemImage: reviewed ? "checkmark.circle.fill" : "checkmark"
              )
              .font(.subheadline.weight(.medium))
            }
            .glassButtonStyle()
            .disabled(reviewed)
            .accessibilityIdentifier("reviewMark.\(domain.name)")
          }
          .buttonBorderShape(.capsule)
        }
        .padding(16)
        .background(Theme.surface, in: Theme.card(22))
        .overlay(Theme.card(22).strokeBorder(Theme.line, lineWidth: 0.5))
      }
    }
  }

  // MARK: Step 3 — organize

  private var organize: some View {
    let now = Date.now
    let ideas = store.items.filter { $0.isInbox && $0.completedAt == nil }
      .sorted { $0.createdAt < $1.createdAt }
    let withoutNext = store.items.filter {
      !$0.isInbox && $0.recurrence == nil && $0.completedAt == nil && $0.nextAction.isEmpty
    }
    let ordered = TaskOrdering.active(withoutNext, now: now)
    return VStack(alignment: .leading, spacing: 16) {
      card(title: text("inbox.title")) {
        if ideas.isEmpty { emptyLine(text("inbox.calm")) }
        ForEach(ideas) { idea in
          HStack(spacing: 8) {
            IdeaRow(idea: idea, strings: text) { editor = EditorPresentation(item: idea) }
            Button {
              store.perform { try store.complete(id: idea.id, expectedCycle: idea.cycleToken) }
            } label: {
              Image(systemName: "archivebox").frame(width: 44, height: 44)
            }
            .buttonStyle(.plain).foregroundStyle(Theme.secondary)
            .accessibilityLabel(text("idea.archive"))
          }
        }
      }
      card(title: text("review.nextActions")) {
        if ordered.isEmpty { emptyLine(text("review.nextActions.empty")) }
        ForEach(ordered.prefix(6)) { item in
          Button {
            nextActionItem = item
          } label: {
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                Text(text("nextAction.add")).font(.caption).foregroundStyle(Theme.accent)
              }
              Spacer()
              Image(systemName: "arrow.turn.down.right").foregroundStyle(Theme.accent)
            }
            .padding(.vertical, 8).padding(.horizontal, 8)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("reviewNextAction.\(item.title)")
        }
      }
    }
  }

  // MARK: Step 4 — priorities

  private var priorities: some View {
    let now = Date.now
    let candidates = TaskOrdering.active(
      store.items.filter { !$0.isInbox && $0.isActive(at: now, calendar: .current) }, now: now)
    let selected = store.items.filter { TaskStore.holdsPrioritySlot($0, at: now) }.count
    return VStack(alignment: .leading, spacing: 12) {
      Text(text("review.priorities.count", selected, TaskStore.maximumPriorities))
        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.prepare)
        .accessibilityIdentifier("priorityCount")
      if candidates.isEmpty { emptyLine(text("review.priorities.empty")) }
      VStack(spacing: 0) {
        ForEach(candidates) { item in
          let isPriority = item.isPriority(at: now, calendar: .current)
          Button {
            do {
              try store.setPriority(id: item.id, !isPriority)
            } catch TaskStore.StoreError.tooManyPriorities {
              limitReached = true
            } catch { store.error = error }
          } label: {
            HStack(spacing: 12) {
              Image(systemName: isPriority ? "star.fill" : "star")
                .foregroundStyle(isPriority ? Theme.prepare : Theme.secondary)
                .frame(width: 28)
              VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.body).foregroundStyle(Theme.ink)
                  .multilineTextAlignment(.leading)
                if let domain = store.domains.first(where: { $0.id == item.domainID }) {
                  MetaLabel(text: domain.name, symbol: domain.symbol).font(.caption)
                    .foregroundStyle(Theme.secondary)
                }
              }
              Spacer()
            }
            .padding(.vertical, 12).padding(.horizontal, 16)
            .frame(minHeight: 52)
            .background(isPriority ? Theme.prepare.opacity(0.08) : Color.clear)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(isPriority ? .isSelected : [])
          .accessibilityIdentifier("choosePriority.\(item.title)")
          Divider().overlay(Theme.line).padding(.leading, 56)
        }
      }
      .background(Theme.surface, in: Theme.card(22))
      .clipShape(Theme.card(22))
      .overlay(Theme.card(22).strokeBorder(Theme.line, lineWidth: 0.5))
    }
  }

  // MARK: Helpers

  private func card<Content: View>(title: String, @ViewBuilder content: () -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 8) {
      SectionCaption(title: title)
      VStack(alignment: .leading, spacing: 0) { content() }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: Theme.card(22))
        .overlay(Theme.card(22).strokeBorder(Theme.line, lineWidth: 0.5))
    }
  }

  private func emptyLine(_ value: String) -> some View {
    Text(value).font(.subheadline).foregroundStyle(Theme.secondary)
      .padding(12).frame(maxWidth: .infinity, alignment: .leading)
  }
}
