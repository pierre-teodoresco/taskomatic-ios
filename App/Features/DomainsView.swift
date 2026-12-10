import SwiftUI
import TaskomaticCore

/// Areas of responsibility with their active tasks and what comes next.
struct DomainsView: View {
  @Environment(TaskStore.self) private var store
  @Environment(AppSettings.self) private var settings
  @State private var editing: DomainEditorPresentation?
  @State private var pendingDeletion: Domain?

  private var text: AppStrings { settings.strings }

  var body: some View {
    let now = Date.now
    List {
      Section {
        ForEach(store.domains) { domain in
          NavigationLink(value: domain.id) {
            DomainSummaryRow(domain: domain, items: store.items, now: now, strings: text)
          }
          .accessibilityIdentifier("domain.\(domain.name)")
          .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
              pendingDeletion = domain
            } label: {
              Label(text("delete"), systemImage: "trash")
            }
            .tint(.red)
            Button {
              editing = DomainEditorPresentation(domain: domain)
            } label: {
              Label(text("domain.edit"), systemImage: "pencil")
            }
          }
        }
      } header: {
        Text(text("domains.subtitle")).font(.subheadline).foregroundStyle(Theme.secondary)
          .textCase(nil).padding(.bottom, 8)
      }
      if store.domains.isEmpty {
        Section {
          Button {
            store.seedDefaultDomains { text("domain.default.\($0)") }
          } label: {
            Label(text("domain.suggested"), systemImage: "sparkles")
              .font(.body.weight(.medium)).frame(minHeight: 44)
          }
          .accessibilityIdentifier("addSuggestedDomains")
        }
      }
      Section {
        Button {
          editing = DomainEditorPresentation()
        } label: {
          Label(text("domain.new"), systemImage: "plus")
            .font(.body.weight(.medium)).foregroundStyle(Theme.accent)
            .frame(minHeight: 44)
        }
        .accessibilityIdentifier("addDomain")
      }
    }
    .listStyle(.insetGrouped)
    .navigationTitle(text("domains.title"))
    .sheet(item: $editing) { DomainEditorView(domain: $0.domain) }
    .confirmationDialog(
      text("domain.delete.title"),
      isPresented: Binding(
        get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
      titleVisibility: .visible
    ) {
      Button(text("delete"), role: .destructive) {
        if let domain = pendingDeletion { store.perform { try store.deleteDomain(domain.id) } }
        pendingDeletion = nil
      }
      Button(text("cancel"), role: .cancel) { pendingDeletion = nil }
    } message: {
      Text(text("domain.delete.body"))
    }
  }
}

struct DomainSummaryRow: View {
  let domain: Domain
  let items: [TaskItem]
  let now: Date
  let strings: AppStrings

  var body: some View {
    let linked = items.filter { $0.domainID == domain.id && !$0.isInbox }
    let active = linked.filter { $0.isActive(at: now, calendar: .current) }
    let next = Anticipation.entries(for: linked, now: now, calendar: .current)
      .first { $0.date != nil }
    HStack(spacing: 14) {
      DomainIcon(symbol: domain.symbol, size: 42)
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 8) {
          Text(domain.name).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
          if domain.needsReview(at: now, calendar: .current) {
            Text(strings("domain.needsReview")).font(.caption2.weight(.semibold))
              .foregroundStyle(Theme.prepare)
              .padding(.horizontal, 6).padding(.vertical, 2)
              .background(Theme.prepare.opacity(0.12), in: Capsule())
          }
        }
        Text(strings.count("domain.active", active.count))
          .font(.subheadline).foregroundStyle(Theme.secondary)
        if let next, let date = next.date {
          Text("\(next.item.title) · \(strings.dueDate(date, now: now))")
            .font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
        }
      }
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }
}

/// One domain: its routines, its tasks and its ideas, with quick capture.
struct DomainDetailView: View {
  let domainID: UUID
  @Environment(TaskStore.self) private var store
  @Environment(AppSettings.self) private var settings
  @Environment(\.dismiss) private var dismiss
  @State private var editor: EditorPresentation?
  @State private var editingDomain = false
  @State private var nextActionItem: TaskItem?

  private var text: AppStrings { settings.strings }

  var body: some View {
    if let domain = store.domains.first(where: { $0.id == domainID }) {
      content(domain)
    } else {
      // Deleted here or on another device.
      ContentUnavailableView(text("domain.missing"), systemImage: "square.grid.2x2")
    }
  }

  private func content(_ domain: Domain) -> some View {
    TimelineView(.periodic(from: .now, by: 60)) { timeline in
      let now = timeline.date
      let linked = store.items.filter { $0.domainID == domain.id }
      let routines = linked.filter { $0.recurrence != nil && !$0.isInbox }
        .sorted {
          ($0.isActive(at: now, calendar: .current) ? .distantPast : $0.nextActivation(calendar: .current) ?? .distantFuture)
            < ($1.isActive(at: now, calendar: .current) ? .distantPast : $1.nextActivation(calendar: .current) ?? .distantFuture)
        }
      let tasks = TaskOrdering.active(
        linked.filter { $0.recurrence == nil && !$0.isInbox && $0.completedAt == nil }, now: now)
      let ideas = linked.filter { $0.isInbox && $0.completedAt == nil }
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
              DomainIcon(symbol: domain.symbol, size: 52)
              VStack(alignment: .leading, spacing: 3) {
                Text(
                  text.count(
                    "domain.active",
                    tasks.count + routines.filter { $0.isActive(at: now, calendar: .current) }.count)
                )
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                Text(
                  domain.lastReviewedAt.map {
                    text(
                      "domain.reviewed",
                      $0.formatted(.relative(presentation: .named).locale(text.locale)))
                  } ?? text("domain.neverReviewed")
                )
                .font(.caption).foregroundStyle(Theme.secondary)
              }
            }
            HStack(spacing: 10) {
              Button {
                editor = EditorPresentation(domainID: domain.id)
              } label: {
                Label(text("domain.addTask"), systemImage: "plus")
                  .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.onAccent)
                  .frame(maxWidth: .infinity)
              }
              .glassButtonStyle(prominent: true)
              .accessibilityIdentifier("domainAddTask")
              Button {
                store.perform { try store.markReviewed(domain: domain.id) }
              } label: {
                Label(text("domain.markReviewed"), systemImage: "checkmark")
                  .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity)
              }
              .glassButtonStyle()
              .accessibilityIdentifier("domainMarkReviewed")
            }
            .buttonBorderShape(.capsule)
            .controlSize(.large)
          }
          if !routines.isEmpty {
            group(text("domain.routines")) {
              ForEach(routines) { item in
                row(
                  item, state: item.isActive(at: now, calendar: .current) ? .active : .waiting,
                  now: now)
              }
            }
          }
          group(text("domain.tasks")) {
            if tasks.isEmpty {
              Text(text("domain.noTasks")).font(.subheadline).foregroundStyle(Theme.secondary)
                .padding(16)
            }
            ForEach(tasks) { item in row(item, state: .active, now: now) }
          }
          if !ideas.isEmpty {
            group(text("inbox.title")) {
              ForEach(ideas) { idea in
                IdeaRow(idea: idea, strings: text) { editor = EditorPresentation(item: idea) }
              }
            }
          }
        }
        .padding(Theme.pagePadding)
      }
      .background(Theme.canvas)
    }
    .navigationTitle(domain.name)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          editingDomain = true
        } label: {
          Label(text("domain.edit"), systemImage: "pencil")
        }
        .accessibilityIdentifier("editDomain")
      }
    }
    .sheet(item: $editor) { presentation in
      TaskEditorView(item: presentation.item, domainID: presentation.domainID)
    }
    .sheet(isPresented: $editingDomain) { DomainEditorView(domain: domain) }
    .nextActionPrompt($nextActionItem, strings: text)
  }

  private func row(_ item: TaskItem, state: TaskRow.State, now: Date) -> some View {
    TaskRow(
      item: item, state: state, strings: text, now: now,
      toggle: {
        store.perform {
          if state == .active {
            try store.complete(id: item.id, expectedCycle: item.cycleToken)
          } else {
            try store.restore(id: item.id, expectedCycle: item.cycleToken)
          }
        }
      }
    ) {
      editor = EditorPresentation(item: item)
    }
    .taskContextMenu(item, strings: text) {
      nextActionItem = item
    } edit: {
      editor = EditorPresentation(item: item)
    }
  }

  private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 8) {
      SectionCaption(title: title)
      VStack(alignment: .leading, spacing: 0) { content() }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: Theme.card(22))
        .overlay(Theme.card(22).strokeBorder(Theme.line, lineWidth: 0.5))
    }
  }
}

struct DomainEditorPresentation: Identifiable {
  let id = UUID()
  var domain: Domain? = nil
}

/// Creates or edits a domain: a name and an icon.
struct DomainEditorView: View {
  let domain: Domain?
  @Environment(TaskStore.self) private var store
  @Environment(AppSettings.self) private var settings
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @State private var symbol = "sparkles"
  @State private var failed = false

  private var text: AppStrings { settings.strings }
  private var canSave: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          HStack(spacing: 14) {
            DomainIcon(symbol: symbol, size: 52)
            TextField(text("domain.name"), text: $name)
              .font(.title3.weight(.semibold))
              .accessibilityIdentifier("domainName")
          }
          .padding(18)
          .background(Theme.surface, in: Theme.card())
          .overlay(Theme.card().strokeBorder(Theme.line, lineWidth: 0.5))
          VStack(alignment: .leading, spacing: 12) {
            SectionCaption(title: text("domain.icon"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 10)], spacing: 10) {
              ForEach(DomainSymbols.all, id: \.self) { value in
                Button {
                  symbol = value
                } label: {
                  Image(systemName: value).font(.title3)
                    .foregroundStyle(symbol == value ? Theme.onAccent : Theme.ink)
                    .frame(width: 52, height: 52)
                    .background(
                      symbol == value ? Theme.accent : Theme.raised,
                      in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(text("symbol.\(value)"))
                .accessibilityAddTraits(symbol == value ? .isSelected : [])
              }
            }
          }
        }
        .padding(Theme.pagePadding)
      }
      .background(Theme.canvas)
      .navigationTitle(text(domain == nil ? "domain.new" : "domain.edit"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            dismiss()
          } label: {
            SheetActionLabel(title: text("cancel"), symbol: "xmark")
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(action: save) {
            SheetActionLabel(title: text("editor.save"), symbol: "checkmark", prominent: true)
          }
          .prominentToolbarAction()
          .disabled(!canSave)
          .accessibilityIdentifier("saveDomain")
        }
      }
      .alert(text("error.title"), isPresented: $failed) {
        Button(text("done")) {}
      } message: {
        Text(text("error.save"))
      }
    }
    .tint(Theme.accent)
    .presentationDragIndicator(.visible)
    .onAppear {
      name = domain?.name ?? ""
      symbol = domain?.symbol ?? "sparkles"
    }
  }

  private func save() {
    do {
      if let domain {
        try store.updateDomain(id: domain.id, name: name, symbol: symbol)
      } else {
        try store.addDomain(name: name, symbol: symbol)
      }
      dismiss()
    } catch { failed = true }
  }
}
