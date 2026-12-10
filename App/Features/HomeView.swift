import SwiftUI
import TaskomaticCore

struct HomeView: View {
  @Environment(TaskStore.self) private var store
  @Environment(AppSettings.self) private var settings
  @Environment(AppRuntime.self) private var runtime
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.colorScheme) private var colorScheme
  @State private var completedFilter = false
  @State private var waitingExpanded = true
  @State private var quickTitle = ""
  @State private var editor: EditorPresentation?
  @State private var settingsPresented = false
  @State private var pendingUndo: PendingUndo?
  @State private var undoFailed = false
  @State private var completionCount = 0
  @State private var path = NavigationPath()
  @State private var reviewPresented = false
  @State private var ideaPresented = false
  @State private var domainFilter: UUID?
  @State private var nextActionItem: TaskItem?
  @FocusState private var quickFocused: Bool
  @Namespace private var filterNamespace

  private var text: AppStrings { settings.strings }

  var body: some View {
    NavigationStack(path: $path) {
      content
        .navigationTitle(text("home.title"))
        .navigationDestination(for: AppRoute.self) { route in
          switch route {
          case .anticipation: AnticipationView()
          case .domains: DomainsView()
          case .inbox: InboxView()
          case .review: EmptyView()
          }
        }
        .navigationDestination(for: UUID.self) { DomainDetailView(domainID: $0) }
        .toolbar {
          ToolbarItem(placement: .topBarTrailing) {
            Button {
              quickFocused = false
              settingsPresented = true
            } label: {
              Label(text("settings.title"), systemImage: "slider.horizontal.3")
            }
            .accessibilityIdentifier("openSettings")
          }
        }
    }
    .sheet(isPresented: $reviewPresented) {
      WeeklyReviewView().preferredColorScheme(colorScheme)
    }
    .sheet(isPresented: $ideaPresented) {
      IdeaCaptureSheet(initialTitle: quickTitle) { quickTitle = "" }
    }
    .alert(
      text("error.title"),
      isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })
    ) {
      Button(text("done")) { store.error = nil }
    } message: {
      Text(text(errorKey))
    }
    .onChange(of: runtime.route) { _, route in open(route) }
    .onChange(of: editor == nil && !reviewPresented) { _, closed in
      if closed { open(runtime.route) }
    }
    .onChange(of: store.domains) { _, domains in
      // A domain deleted here or on another device must not stay selected.
      if let filter = domainFilter, !domains.contains(where: { $0.id == filter }) {
        domainFilter = nil
      }
    }
    .onAppear { open(runtime.route) }
  }

  private var errorKey: String {
    switch store.error as? TaskStore.StoreError {
    case .refreshAfterSave: "error.refreshAfterSave"
    case .tooManyPriorities: "priority.limit"
    default: "error.save"
    }
  }

  /// Opens a notification's destination. A sheet already on screen is closed first, since
  /// only one sheet can be presented and a pushed screen would be hidden under it.
  private func open(_ route: AppRoute?) {
    guard let route else { return }
    // Never discard an open editor or review: the route waits until they are closed.
    guard editor == nil, !reviewPresented || route == .review else { return }
    runtime.route = nil
    quickFocused = false
    let covered = settingsPresented || ideaPresented
    settingsPresented = false
    ideaPresented = false
    Task { @MainActor in
      if covered { try? await Task.sleep(for: .milliseconds(450)) }
      if route == .review {
        reviewPresented = true
      } else {
        path = NavigationPath([route])
      }
    }
  }

  private var content: some View {
    TimelineView(.periodic(from: .now, by: 30)) { timeline in
      let now = timeline.date
      let tasks = store.items.filter {
        !$0.isInbox && (domainFilter == nil || $0.domainID == domainFilter)
      }
      let active = TaskOrdering.active(
        tasks.filter { $0.isActive(at: now, calendar: .current) }, now: now)
      let waiting = tasks.filter {
        $0.recurrence != nil && !$0.isActive(at: now, calendar: .current)
      }
      .sorted {
        ($0.nextActivation(calendar: .current) ?? .distantFuture)
          < ($1.nextActivation(calendar: .current) ?? .distantFuture)
      }
      // Archived ideas stay out of the task archive.
      let completed = store.items.filter {
        $0.recurrence == nil && $0.completedAt != nil && !$0.isInbox
          && (domainFilter == nil || $0.domainID == domainFilter)
      }
        .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }

      List {
        Section {
          VStack(alignment: .leading, spacing: 20) {
            Text(text("home.subtitle")).font(.subheadline).foregroundStyle(Theme.secondary)
              .padding(.horizontal, 4)
            prioritiesCard(now: now)
            dashboard(now: now)
            VStack(alignment: .leading, spacing: 10) {
              filters(activeCount: active.count)
              if !store.domains.isEmpty { domainChips(now: now) }
            }
          }
          .plainListRow()
        }
        if completedFilter {
          if completed.isEmpty {
            Section { emptyState(kind: .archive).plainListRow() }
          } else {
            taskSection(completed, state: .completed)
          }
        } else {
          if active.isEmpty {
            Section {
              emptyState(
                kind: domainFilter != nil
                  ? .domain : store.items.allSatisfy(\.isInbox) ? .first : .done
              ).plainListRow()
            }
          } else {
            taskSection(active, state: .active)
          }

          if !waiting.isEmpty {
            Section {
              // A row rather than a header: plain-style headers pin while scrolling.
              Button {
                withAnimation(animation) { waitingExpanded.toggle() }
              } label: {
                HStack {
                  SectionCaption(title: text("section.waiting"))
                  Text("\(waiting.count)").font(.caption.weight(.medium)).foregroundStyle(
                    Theme.secondary)
                  Spacer()
                  Image(systemName: waitingExpanded ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary)
                }.frame(minHeight: 44).contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .plainListRow()
              if waitingExpanded {
                ForEach(waiting) { item in taskRow(item, state: .waiting) }
              }
            }
          }
          if !store.items.isEmpty && !settings.remindersEnabled
            && !settings.reminderPromptDismissed
          {
            Section { reminderPrompt.plainListRow() }
          }
        }
      }
      // Plain style, as in Messages and Mail: iOS rounds a swiped row into a platter only here.
      .listStyle(.plain)
      .listSectionSpacing(24)
      .scrollContentBackground(.hidden)
      .contentMargins(.horizontal, Theme.pagePadding, for: .scrollContent)
      .contentMargins(.top, 4, for: .scrollContent)
      .scrollDismissesKeyboard(.interactively)
      .contentShape(Rectangle())
      .simultaneousGesture(TapGesture().onEnded { quickFocused = false })
    }
    .background(Theme.listCanvas)
    .floatingBottomBar { bottomBar }
    .sheet(item: $editor) { presentation in
      TaskEditorView(
        item: presentation.item, initialTitle: presentation.initialTitle,
        domainID: presentation.domainID
      ) {
        quickTitle = ""
        completedFilter = false
      }
    }
    .nextActionPrompt($nextActionItem, strings: text)
    .sheet(isPresented: $settingsPresented) {
      // Forward the window's resolved appearance, including System, to this presentation.
      SettingsView().preferredColorScheme(colorScheme)
    }
    .sensoryFeedback(.success, trigger: completionCount)
  }

  private var canQuickAdd: Bool {
    !quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var animation: Animation? { reduceMotion ? nil : .snappy(duration: 0.25) }

  private static let filterInset: CGFloat = 4

  private func filters(activeCount: Int) -> some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
    return layout {
      filterButton(text("filter.active"), count: activeCount, selected: !completedFilter) {
        withAnimation(animation) { completedFilter = false }
      }.accessibilityIdentifier("filter.active")
      filterButton(text("filter.completed"), selected: completedFilter) {
        withAnimation(animation) { completedFilter = true }
      }.accessibilityIdentifier("filter.completed")
    }
    .padding(Self.filterInset)
    .background(Theme.raised, in: Theme.card())
  }

  private func filterButton(
    _ title: String, count: Int? = nil, selected: Bool, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 7) {
        Text(title).font(.subheadline.weight(.semibold))
        if let count {
          Text("\(count)").font(.caption.weight(.semibold)).monospacedDigit()
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(selected ? Theme.accentSoft : Theme.line, in: Capsule())
            .foregroundStyle(selected ? Theme.accent : Theme.secondary)
        }
      }
      .foregroundStyle(selected ? Theme.ink : Theme.secondary)
      .frame(maxWidth: .infinity, minHeight: 44)
      .contentShape(Rectangle())
      .background {
        if selected {
          // Concentric with the track so the thumb reads as the same material, inset.
          Theme.card(Theme.corner - Self.filterInset).fill(Theme.surface)
            .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
            .matchedGeometryEffect(id: "filterThumb", in: filterNamespace)
        }
      }
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func taskSection(_ items: [TaskItem], state: TaskRow.State) -> some View {
    Section {
      ForEach(items) { item in taskRow(item, state: state) }
    }
  }

  /// A task row with Mail-style swipe actions: leading completes (or restores), trailing deletes.
  /// Full swipes run the first action; VoiceOver exposes both as row actions. The row keeps the
  /// system background: only that background becomes the rounded platter shown while swiping.
  private func taskRow(_ item: TaskItem, state: TaskRow.State) -> some View {
    TaskRow(
      item: item, state: state, strings: text,
      domain: domainFilter == nil ? store.domains.first { $0.id == item.domainID } : nil,
      toggle: { toggle(item, state: state) }
    ) {
      quickFocused = false
      editor = EditorPresentation(item: item)
    }
    .taskListRowStyle()
    .taskContextMenu(item, strings: text) {
      nextActionItem = item
    } edit: {
      editor = EditorPresentation(item: item)
    }
    .swipeActions(edge: .leading, allowsFullSwipe: true) {
      Button {
        toggle(item, state: state)
      } label: {
        Label(
          text(state == .active ? "swipe.complete" : "swipe.restore"),
          systemImage: state == .active ? "checkmark" : "arrow.uturn.backward"
        )
        .labelStyle(.iconOnly)
      }
      .tint(state == .active ? Theme.accent : Color.gray)
      .accessibilityIdentifier(state == .active ? "swipe.complete" : "swipe.restore")
    }
    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
      Button(role: .destructive) {
        delete(item)
      } label: {
        Label(text("delete"), systemImage: "trash").labelStyle(.iconOnly)
      }
      // The app-wide accent tint would otherwise override the destructive red.
      .tint(.red)
      .accessibilityIdentifier("swipe.delete")
    }
  }

  private enum EmptyKind { case first, done, archive, domain }

  private func emptyState(kind: EmptyKind) -> some View {
    let (title, body): (String, String) =
      switch kind {
      case .first: ("empty.title", "empty.body")
      case .done: ("empty.done.title", "empty.done.body")
      case .archive: ("empty.archive.title", "empty.archive.body")
      case .domain: ("empty.domain.title", "empty.domain.body")
      }
    return VStack(spacing: 18) {
      Image(systemName: kind == .archive ? "tray" : kind == .done ? "checkmark" : "text.badge.plus")
        .font(.system(size: 32, weight: .light))
        .foregroundStyle(Theme.accent)
        .frame(width: 82, height: 82)
        .background(Theme.accentSoft, in: Theme.card())
        .accessibilityHidden(true)
      VStack(spacing: 9) {
        Text(text(title)).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
        Text(text(body)).font(.subheadline).foregroundStyle(Theme.secondary)
          .multilineTextAlignment(.center).lineSpacing(4).frame(maxWidth: 290)
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 48)
  }

  private var bottomBar: some View {
    // Spacing stays below the 10 pt gaps so the shapes only blend while they animate.
    GlassGroup(spacing: 8) {
      VStack(spacing: 10) {
        if let pendingUndo {
          HStack {
            Label(
              text(pendingUndo.isDeletion ? "undo.deleted" : "undo.completed"),
              systemImage: pendingUndo.isDeletion ? "trash.fill" : "checkmark.circle.fill"
            )
            .font(.subheadline).foregroundStyle(Theme.ink)
            Spacer()
            Button(text("undo.action")) { undo(pendingUndo) }
              .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
              .frame(minHeight: 44)
              .accessibilityIdentifier("undoAction")
          }
          .padding(.leading, 20).padding(.trailing, 16).padding(.vertical, 4)
          .glassLayer(in: Theme.card())
          .transition(.move(edge: .bottom).combined(with: .opacity))
          .task(id: pendingUndo.id) {
            // VoiceOver users hear the result and keep the banner until they act or a new
            // action replaces it; six seconds is too short to reach the button.
            AccessibilityNotification.Announcement(
              text(pendingUndo.isDeletion ? "undo.deleted" : "undo.completed")
            ).post()
            guard !voiceOverEnabled else { return }
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, !undoFailed else { return }
            withAnimation(animation) { self.pendingUndo = nil }
          }
        }
        HStack(alignment: .bottom, spacing: 10) {
          Button {
            quickFocused = false
            editor = EditorPresentation(initialTitle: quickTitle, domainID: domainFilter)
          } label: {
            Image(systemName: "plus").font(.system(size: 20, weight: .medium))
              .foregroundStyle(Theme.ink).frame(width: 52, height: 52)
              .contentShape(Circle())
          }
          .buttonStyle(.plain)
          .glassLayer(in: Circle(), interactive: true)
          .accessibilityLabel(text("quick.details"))
          .accessibilityIdentifier("newTaskDetails")

          HStack(spacing: 4) {
            TextField(text("quick.placeholder"), text: $quickTitle)
              .font(.body).foregroundStyle(Theme.ink).focused($quickFocused)
              .submitLabel(.done).onSubmit(addQuickTask)
              .padding(.leading, 20).padding(.vertical, 14)
              .accessibilityIdentifier("quickAdd")
            Button {
              if canQuickAdd { addQuickIdea() } else {
                quickFocused = false
                ideaPresented = true
              }
            } label: {
              Image(systemName: "lightbulb").font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.idea).frame(width: 40, height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, canQuickAdd ? 0 : 8)
            .accessibilityLabel(text(canQuickAdd ? "quick.idea" : "idea.new"))
            .accessibilityIdentifier("quickIdea")
            if canQuickAdd {
              Button(action: addQuickTask) {
                Image(systemName: "arrow.up").font(.system(size: 17, weight: .semibold))
                  .foregroundStyle(Theme.onAccent).frame(width: 40, height: 40)
                  .background(Theme.accent, in: Circle())
                  .frame(width: 44, height: 52)
                  .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .padding(.trailing, 2)
              .transition(.scale.combined(with: .opacity))
              .accessibilityLabel(text("quick.add"))
              .accessibilityIdentifier("quickAddSubmit")
            }
          }
          .frame(minHeight: 52)
          .glassLayer(in: Theme.card())
        }
      }
    }
    .animation(animation, value: canQuickAdd)
    .padding(.horizontal, Theme.barPadding).padding(.top, 8).padding(.bottom, 8)
  }

  // MARK: Dashboard

  @ViewBuilder
  private func prioritiesCard(now: Date) -> some View {
    let priorities = store.items.filter {
      !$0.isInbox && $0.isPriority(at: now, calendar: .current)
        && $0.isActive(at: now, calendar: .current)
    }
    if !priorities.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        Label(text("priorities.title"), systemImage: "star.fill")
          .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.prepare)
        ForEach(priorities) { item in
          Button {
            quickFocused = false
            editor = EditorPresentation(item: item)
          } label: {
            VStack(alignment: .leading, spacing: 2) {
              Text(item.title).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
              if !item.nextAction.isEmpty {
                Text(item.nextAction).font(.footnote).foregroundStyle(Theme.secondary)
                  .lineLimit(1)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("priority.\(item.title)")
        }
      }
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Theme.prepare.opacity(0.08), in: Theme.card(20))
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("prioritiesCard")
    }
  }

  private func dashboard(now: Date) -> some View {
    let entries = Anticipation.entries(for: store.items, now: now, calendar: .current)
    let upcoming = entries.filter {
      $0.kind == .prepare || ($0.kind == .todo && $0.date != nil && $0.horizon <= .week)
    }
    let ideas = store.items.filter { $0.isInbox && $0.completedAt == nil }
    let stale = store.domains.filter { $0.needsReview(at: now, calendar: .current) }.count
    let reviewDone = settings.reviewDoneThisWeek(at: now)
    let progress = settings.reviewProgress(at: now).count
    let columns =
      dynamicTypeSize.isAccessibilitySize
      ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 10), GridItem(.flexible())]
    return LazyVGrid(columns: columns, spacing: 10) {
      tile(.anticipation) {
        DashboardTile(
          title: text("anticipation.title"), value: "\(upcoming.count)",
          detail: upcoming.first.map { entry in
            entry.date.map { "\(entry.item.title) · \(text.dueDate($0, now: now))" }
              ?? entry.item.title
          } ?? text("anticipation.calm"),
          symbol: "binoculars", tint: Theme.prepare,
          highlighted: upcoming.contains { $0.kind == .prepare })
      }
      tile(.inbox) {
        DashboardTile(
          title: text("inbox.title"), value: "\(ideas.count)",
          detail: ideas.isEmpty ? text("inbox.calm") : text.count("inbox.count", ideas.count),
          symbol: "tray", tint: Theme.idea, highlighted: !ideas.isEmpty)
      }
      tile(.domains) {
        DashboardTile(
          title: text("domains.title"), value: "\(store.domains.count)",
          detail: stale == 0 ? text("domains.calm") : text.count("domains.stale", stale),
          symbol: "square.grid.2x2", tint: Theme.accent)
      }
      Button {
        quickFocused = false
        reviewPresented = true
      } label: {
        DashboardTile(
          title: text("review.title"), value: reviewDone ? "✓" : "\(progress)/4",
          detail: text(
            reviewDone ? "review.done" : progress > 0 ? "review.resume" : "review.start"),
          symbol: "checklist", tint: Theme.routine, highlighted: !reviewDone)
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("openReview")
    }
  }

  private func tile<Label: View>(_ route: AppRoute, @ViewBuilder label: () -> Label) -> some View {
    Button {
      quickFocused = false
      path.append(route)
    } label: {
      label()
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("open.\(route.rawValue)")
  }

  private func domainChips(now: Date) -> some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        FilterChip(title: text("domain.all"), selected: domainFilter == nil) {
          withAnimation(animation) { domainFilter = nil }
        }
        .accessibilityIdentifier("domainFilter.all")
        ForEach(store.domains) { domain in
          let count = store.items.filter {
            $0.domainID == domain.id && !$0.isInbox && $0.isActive(at: now, calendar: .current)
          }.count
          FilterChip(
            title: domain.name, symbol: domain.symbol, count: count,
            selected: domainFilter == domain.id
          ) {
            withAnimation(animation) {
              domainFilter = domainFilter == domain.id ? nil : domain.id
            }
          }
          .accessibilityIdentifier("domainFilter.\(domain.name)")
        }
      }
      .padding(.horizontal, 2)
    }
    .scrollClipDisabled()
  }

  private var reminderPrompt: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: "bell.badge").font(.title3).foregroundStyle(Theme.accent)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 6) {
          Text(text("permission.title")).font(.subheadline.weight(.semibold)).foregroundStyle(
            Theme.ink)
          Text(text("permission.body")).font(.footnote).foregroundStyle(Theme.secondary)
        }
      }
      HStack(spacing: 10) {
        Button {
          settingsPresented = true
        } label: {
          Text(text("permission.enable")).foregroundStyle(Theme.onAccent)
        }
        .font(.subheadline.weight(.semibold))
        .glassButtonStyle(prominent: true)
        Button(text("permission.later")) { settings.reminderPromptDismissed = true }
          .font(.subheadline).foregroundStyle(Theme.secondary)
          .glassButtonStyle()
      }
      .buttonBorderShape(.capsule)
      .controlSize(.large)
    }
    .padding(18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Theme.accentSoft.opacity(0.7), in: Theme.card())
  }

  private func addQuickIdea() {
    store.perform {
      try store.add(TaskDraft(title: quickTitle, domainID: domainFilter, isInbox: true))
      quickTitle = ""
      quickFocused = false
      AccessibilityNotification.Announcement(text("idea.saved")).post()
    }
  }

  private func addQuickTask() {
    store.perform {
      try store.add(TaskDraft(title: quickTitle, domainID: domainFilter))
      quickTitle = ""
      completedFilter = false
      quickFocused = false
    }
  }

  private func toggle(_ item: TaskItem, state: TaskRow.State) {
    withAnimation(animation) {
      store.perform {
        if state == .active {
          if let undo = try store.complete(id: item.id, expectedCycle: item.cycleToken) {
            undoFailed = false
            pendingUndo = .completion(undo)
            completionCount += 1
          }
        } else {
          try store.restore(id: item.id, expectedCycle: item.cycleToken)
        }
      }
    }
  }

  private func delete(_ item: TaskItem) {
    withAnimation(animation) {
      store.perform {
        try store.delete(item.id)
        undoFailed = false
        pendingUndo = .deletion(item)
      }
    }
  }

  private func undo(_ pending: PendingUndo) {
    do {
      switch pending.kind {
      case .completion(let undo): try store.undoCompletion(undo)
      case .deletion(let item): try store.undoDeletion(item)
      }
      withAnimation(animation) { pendingUndo = nil }
      undoFailed = false
    } catch {
      undoFailed = true
      store.error = error
    }
  }
}

/// The last reversible action, offered in the floating undo banner.
private struct PendingUndo: Identifiable {
  enum Kind {
    case completion(CompletionUndo)
    case deletion(TaskItem)
  }

  let kind: Kind
  /// Unique per action so the banner timer restarts even for the same task.
  let id = UUID()

  static func completion(_ undo: CompletionUndo) -> Self { Self(kind: .completion(undo)) }
  static func deletion(_ item: TaskItem) -> Self { Self(kind: .deletion(item)) }

  var isDeletion: Bool {
    if case .deletion = kind { true } else { false }
  }
}
