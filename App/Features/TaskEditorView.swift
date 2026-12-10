import SwiftUI
import TaskomaticCore

struct TaskEditorView: View {
  @Environment(TaskStore.self) private var store
  @Environment(AppSettings.self) private var settings
  @Environment(AppRuntime.self) private var runtime
  @Environment(\.dismiss) private var dismiss
  private let item: TaskItem?
  private let onCreated: () -> Void
  private let initial: TaskDraft
  private let initialPriority: Bool
  @State private var draft: TaskDraft
  @State private var priority: Bool
  private enum Confirmation { case deletion, discard }
  @State private var confirmation: Confirmation?
  @State private var saveFailed = false
  @State private var priorityLimit = false
  @FocusState private var titleFocused: Bool
  /// Returning from the recurrence picker re-runs `.task`; focus the title only once.
  @State private var focusedOnce = false

  static let leadOptions = [0, 1, 2, 3, 7, 14, 30]

  init(
    item: TaskItem?, initialTitle: String = "", domainID: UUID? = nil, isInbox: Bool = false,
    onCreated: @escaping () -> Void = {}
  ) {
    self.item = item
    self.onCreated = onCreated
    let initial =
      item.map(TaskDraft.init(item:))
      ?? TaskDraft(title: initialTitle, domainID: domainID, isInbox: isInbox)
    self.initial = initial
    let isPriority = item?.isPriority(at: .now, calendar: .current) ?? false
    initialPriority = isPriority
    _draft = State(initialValue: initial)
    _priority = State(initialValue: isPriority)
  }

  private var text: AppStrings { settings.strings }
  private var hasChanges: Bool { draft != initial || priority != initialPriority }
  private var recurrence: Recurrence? { draft.recurrence }
  private var isIdea: Bool { initial.isInbox }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          Surface {
            VStack(alignment: .leading, spacing: 0) {
              TextField(
                text(isIdea ? "idea.title" : "editor.title"), text: $draft.title, axis: .vertical)
                .font(.title2.weight(.semibold)).foregroundStyle(Theme.ink)
                .focused($titleFocused).lineLimit(1...5)
                .accessibilityIdentifier("editorTitle")
                .padding(20)
              Rectangle().fill(Theme.line).frame(height: 0.5).padding(.horizontal, 20)
              TextField(text("editor.note"), text: $draft.note, axis: .vertical)
                .font(.body).foregroundStyle(Theme.ink).lineLimit(4...12)
                .accessibilityIdentifier("editorNote")
                .padding(20)
            }
          }

          if isIdea { ideaBanner }

          nextActionSection

          detailsSection

          VStack(alignment: .leading, spacing: 12) {
            SectionCaption(title: text("editor.repeat"))
            Surface {
              NavigationLink {
                RecurrencePicker(recurrence: $draft.recurrence)
                  // Coming back must not raise the keyboard over the lower sections.
                  .onAppear { titleFocused = false }
              } label: {
                HStack(spacing: 12) {
                  Image(systemName: "repeat").foregroundStyle(Theme.accent)
                    .frame(width: 36, height: 36).background(
                      Theme.accentSoft, in: Theme.card(Theme.corner - 16))
                  Text(recurrence.map(text.recurrence) ?? text("editor.once"))
                    .font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                  Spacer()
                  Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondary)
                }.padding(16)
              }.accessibilityIdentifier("editRecurrence")
            }
            if recurrence != nil {
              Text(text("editor.after")).font(.footnote).foregroundStyle(Theme.secondary)
            }
          }

          if let completed = item?.completedAt {
            VStack(spacing: 14) {
              detail(text("editor.last"), date: completed)
              if let next = recurrence?.nextActivation(after: completed, calendar: .current) {
                detail(text("editor.next"), date: next)
              }
            }.padding(.horizontal, 4)
          }

          if !draft.isInbox {
            Toggle(isOn: $priority) {
              Label(text("priority.toggle"), systemImage: "star")
                .font(.body.weight(.medium))
            }
            .tint(Theme.accent)
            .padding(16)
            .background(Theme.surface, in: Theme.card())
            .overlay(Theme.card().strokeBorder(Theme.line, lineWidth: 0.5))
            .accessibilityIdentifier("priorityToggle")
          }

          if isIdea {
            PrimaryButton(title: text("idea.organize"), symbol: "arrow.right.circle") {
              draft.isInbox = false
              save()
            }
            .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("organizeIdea")
          }

          if item != nil {
            Button(role: .destructive) {
              confirmation = .deletion
            } label: {
              Label(text("editor.delete"), systemImage: "trash")
                .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity)
            }
            .glassButtonStyle()
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(.red)
            .accessibilityIdentifier("deleteTask")
          }
        }
        .padding(Theme.pagePadding)
      }
      .scrollDismissesKeyboard(.interactively)
      .background(Theme.canvas)
      .navigationTitle(
        text(isIdea ? (item == nil ? "idea.new" : "idea.edit") : item == nil ? "editor.new" : "editor.edit"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            if hasChanges { confirmation = .discard } else { dismiss() }
          } label: {
            SheetActionLabel(title: text("cancel"), symbol: "xmark")
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button {
            save()
          } label: {
            SheetActionLabel(
              title: text(item == nil ? "editor.add" : "editor.save"), symbol: "checkmark",
              prominent: true)
          }
          .prominentToolbarAction()
          .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          .accessibilityIdentifier("saveTask")
        }
      }
      .confirmationDialog(
        text(confirmation == .deletion ? "editor.delete.title" : "editor.discard.title"),
        isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
        titleVisibility: .visible
      ) {
        if confirmation == .deletion {
          Button(text("delete"), role: .destructive) {
            guard let item else { return }
            do {
              try store.delete(item.id)
              dismiss()
            } catch { saveFailed = true }
          }
          Button(text("cancel"), role: .cancel) {}
        } else {
          Button(text("editor.discard"), role: .destructive) { dismiss() }
          Button(text("editor.keepEditing")) { confirmation = nil }
        }
      } message: {
        Text(
          text(
            confirmation == .deletion
              ? (runtime.cloudEnabled ? "editor.delete.body" : "editor.delete.localBody")
              : "editor.discard.body"))
      }
      .alert(text("error.title"), isPresented: $saveFailed) {
        // A refused priority leaves the task saved: close rather than invite a second save.
        Button(text("done")) { if priorityLimit { dismiss() } }
      } message: {
        Text(text(priorityLimit ? "priority.limit" : "error.save"))
      }
      .task {
        if item == nil, !focusedOnce {
          try? await Task.sleep(for: .milliseconds(300))
          guard !Task.isCancelled else { return }
          focusedOnce = true
          titleFocused = true
        }
      }
    }
    .tint(Theme.accent)
    .presentationDragIndicator(.visible)
    .interactiveDismissDisabled(hasChanges)
  }

  private func detail(_ title: String, date: Date) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(title).foregroundStyle(Theme.secondary)
      Spacer()
      Text(date.formatted(.dateTime.day().month(.abbreviated).year().locale(text.locale)))
        .foregroundStyle(Theme.ink)
    }.font(.footnote)
  }

  private var ideaBanner: some View {
    HStack(alignment: .top, spacing: 12) {
      FormIcon(symbol: "lightbulb", tint: Theme.idea)
      VStack(alignment: .leading, spacing: 4) {
        Text(text("idea.banner.title")).font(.subheadline.weight(.semibold))
          .foregroundStyle(Theme.ink)
        Text(text("idea.banner.body")).font(.footnote).foregroundStyle(Theme.secondary)
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Theme.idea.opacity(0.1), in: Theme.card())
  }

  private var nextActionSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      SectionCaption(title: text("nextAction.title"))
      Surface {
        HStack(spacing: 12) {
          Image(systemName: "arrow.turn.down.right").foregroundStyle(Theme.accent)
            .accessibilityHidden(true)
          TextField(text("nextAction.placeholder"), text: $draft.nextAction, axis: .vertical)
            .font(.body).foregroundStyle(Theme.ink).lineLimit(1...4)
            .accessibilityIdentifier("editorNextAction")
        }
        .padding(16)
      }
      Text(text("nextAction.help")).font(.footnote).foregroundStyle(Theme.secondary)
    }
  }

  private var detailsSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      SectionCaption(title: text("editor.organize"))
      Surface {
        VStack(spacing: 0) {
          HStack(spacing: 12) {
            FormIcon(symbol: store.domains.first { $0.id == draft.domainID }?.symbol ?? "square.grid.2x2")
            Text(text("domain.title")).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            Picker(text("domain.title"), selection: $draft.domainID) {
              Text(text("domain.none")).tag(UUID?.none)
              ForEach(store.domains) { domain in
                Label(domain.name, systemImage: domain.symbol).tag(UUID?.some(domain.id))
              }
            }
            .labelsHidden()
            .accessibilityIdentifier("domainPicker")
          }
          .padding(16)
          if recurrence == nil {
            Divider().overlay(Theme.line).padding(.leading, 64)
            Toggle(
              isOn: Binding(
                get: { draft.dueDate != nil },
                set: { enabled in
                  draft.dueDate =
                    enabled
                    ? Calendar.current.date(
                      byAdding: .day, value: 7, to: Calendar.current.startOfDay(for: .now))
                    : nil
                  draft.leadDays = enabled ? 3 : 0
                })
            ) {
              HStack(spacing: 12) {
                FormIcon(symbol: "calendar")
                Text(text("due.title")).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
              }
            }
            .tint(Theme.accent)
            .padding(16)
            .accessibilityIdentifier("dueToggle")
            if let due = draft.dueDate {
              DatePicker(
                text("due.date.label"),
                selection: Binding(get: { due }, set: { draft.dueDate = $0 }),
                displayedComponents: .date
              )
              .padding(.horizontal, 16).padding(.bottom, 12)
              .accessibilityIdentifier("duePicker")
              Divider().overlay(Theme.line).padding(.leading, 64)
              HStack(spacing: 12) {
                FormIcon(symbol: "hourglass", tint: Theme.prepare)
                VStack(alignment: .leading, spacing: 2) {
                  Text(text("lead.title")).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                  Text(text("lead.help")).font(.caption).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 8)
                Picker(text("lead.title"), selection: $draft.leadDays) {
                  // A restored or synced value outside the presets stays selectable.
                  let options = Set(Self.leadOptions + [draft.leadDays]).sorted()
                  ForEach(options, id: \.self) { Text(text.lead($0)).tag($0) }
                }
                .labelsHidden()
                .accessibilityIdentifier("leadPicker")
              }
              .padding(16)
            }
          }
        }
      }
      if recurrence != nil {
        Text(text("due.routine")).font(.footnote).foregroundStyle(Theme.secondary)
      }
    }
  }

  private func save() {
    do {
      priorityLimit = false
      let id: UUID
      if let item {
        try store.edit(original: item, draft: draft)
        id = item.id
      } else {
        id = try store.add(draft)
        onCreated()
      }
      if priority != initialPriority && !draft.isInbox {
        do {
          try store.setPriority(id: id, priority)
        } catch TaskStore.StoreError.tooManyPriorities {
          // The task itself is saved; only the fourth priority is refused.
          priorityLimit = true
          saveFailed = true
          return
        }
      }
      dismiss()
    } catch { saveFailed = true }
  }
}
