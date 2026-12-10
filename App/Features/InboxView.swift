import SwiftUI
import TaskomaticCore

/// Ideas captured without structure, waiting to become tasks.
struct InboxView: View {
  @Environment(TaskStore.self) private var store
  @Environment(AppSettings.self) private var settings
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var newIdea = ""
  @State private var editor: EditorPresentation?
  @FocusState private var focused: Bool

  private var text: AppStrings { settings.strings }
  private var animation: Animation? { reduceMotion ? nil : .snappy(duration: 0.25) }

  var body: some View {
    let ideas = store.items.filter { $0.isInbox && $0.completedAt == nil }
      .sorted { $0.createdAt > $1.createdAt }
    List {
      Section {
        VStack(alignment: .leading, spacing: 16) {
          Text(text("inbox.subtitle")).font(.subheadline).foregroundStyle(Theme.secondary)
            .padding(.horizontal, 4)
          HStack(spacing: 4) {
            TextField(text("inbox.placeholder"), text: $newIdea)
              .focused($focused).submitLabel(.done).onSubmit(add)
              .padding(.leading, 18).padding(.vertical, 14)
              .accessibilityIdentifier("inboxField")
            if !newIdea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
              Button(action: add) {
                Image(systemName: "arrow.up").font(.system(size: 16, weight: .semibold))
                  .foregroundStyle(Theme.onAccent).frame(width: 36, height: 36)
                  .background(Theme.accent, in: Circle())
                  .frame(width: 44, height: 50)
              }
              .buttonStyle(.plain)
              .accessibilityLabel(text("inbox.add"))
              .accessibilityIdentifier("inboxSubmit")
            }
          }
          .background(Theme.raised, in: Theme.card(20))
        }
        .plainListRow()
      }
      if ideas.isEmpty {
        Section {
          VStack(spacing: 12) {
            Image(systemName: "tray").font(.system(size: 30, weight: .light))
              .foregroundStyle(Theme.idea).accessibilityHidden(true)
            Text(text("inbox.empty.title")).font(.title3.weight(.semibold))
            Text(text("inbox.empty.body")).font(.subheadline).foregroundStyle(Theme.secondary)
              .multilineTextAlignment(.center).frame(maxWidth: 290)
          }
          .frame(maxWidth: .infinity).padding(.vertical, 40)
          .plainListRow()
        }
      } else {
        Section {
          ForEach(ideas) { idea in
            IdeaRow(idea: idea, strings: text, domain: store.domains.first { $0.id == idea.domainID }) {
              focused = false
              editor = EditorPresentation(item: idea)
            }
            .taskListRowStyle()
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
              Button {
                editor = EditorPresentation(item: idea)
              } label: {
                Label(text("idea.organize"), systemImage: "arrow.right.circle")
              }
              .tint(Theme.accent)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
              Button(role: .destructive) {
                withAnimation(animation) { store.perform { try store.delete(idea.id) } }
              } label: {
                Label(text("delete"), systemImage: "trash")
              }
              .tint(.red)
              Button {
                withAnimation(animation) {
                  store.perform {
                    try store.complete(id: idea.id, expectedCycle: idea.cycleToken)
                  }
                }
              } label: {
                Label(text("idea.archive"), systemImage: "archivebox")
              }
              .tint(.gray)
              .accessibilityIdentifier("archiveIdea")
            }
          }
        } footer: {
          Text(text("inbox.footer")).font(.footnote).foregroundStyle(Theme.secondary)
            .padding(.top, 8)
        }
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .contentMargins(.horizontal, Theme.pagePadding, for: .scrollContent)
    .scrollDismissesKeyboard(.interactively)
    .background(Theme.listCanvas)
    .navigationTitle(text("inbox.title"))
    .navigationBarTitleDisplayMode(.large)
    .sheet(item: $editor) { presentation in
      TaskEditorView(item: presentation.item)
    }
  }

  private func add() {
    let title = newIdea
    store.perform {
      try store.add(TaskDraft(title: title, isInbox: true))
      newIdea = ""
    }
  }
}

struct IdeaRow: View {
  let idea: TaskItem
  let strings: AppStrings
  var domain: Domain? = nil
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: "lightbulb").font(.system(size: 19)).foregroundStyle(Theme.idea)
          .frame(width: 30, height: 30).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text(idea.title).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
            .multilineTextAlignment(.leading)
          if !idea.note.isEmpty {
            Text(idea.note).font(.subheadline).foregroundStyle(Theme.secondary).lineLimit(2)
              .multilineTextAlignment(.leading)
          }
          HStack(spacing: 10) {
            Text(idea.createdAt.formatted(.relative(presentation: .named).locale(strings.locale)))
            if let domain { MetaLabel(text: domain.name, symbol: domain.symbol) }
          }
          .font(.caption).foregroundStyle(Theme.secondary)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
          .foregroundStyle(Theme.secondary).padding(.top, 6).accessibilityHidden(true)
      }
      .padding(.vertical, 12).padding(.leading, 12).padding(.trailing, 16)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("idea.\(idea.title)")
    .accessibilityHint(strings("idea.organize.hint"))
  }
}

/// Captures an idea in seconds: a title, and an optional note.
struct IdeaCaptureSheet: View {
  var initialTitle = ""
  var onSaved: () -> Void = {}
  @Environment(TaskStore.self) private var store
  @Environment(AppSettings.self) private var settings
  @Environment(\.dismiss) private var dismiss
  @State private var title = ""
  @State private var note = ""
  @FocusState private var titleFocused: Bool

  private var text: AppStrings { settings.strings }
  private var canSave: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: 14) {
        Surface {
          VStack(spacing: 0) {
            TextField(text("idea.title"), text: $title, axis: .vertical)
              .font(.title3.weight(.semibold)).lineLimit(1...4)
              .focused($titleFocused).submitLabel(.done)
              .onSubmit { if canSave { save() } }
              .padding(18)
              .accessibilityIdentifier("ideaTitle")
            Rectangle().fill(Theme.line).frame(height: 0.5).padding(.horizontal, 18)
            TextField(text("editor.note"), text: $note, axis: .vertical)
              .lineLimit(2...6).padding(18)
              .accessibilityIdentifier("ideaNote")
          }
        }
        Text(text("idea.capture.help")).font(.footnote).foregroundStyle(Theme.secondary)
          .padding(.horizontal, 4)
        Spacer()
      }
      .padding(Theme.pagePadding)
      .background(Theme.canvas)
      .navigationTitle(text("idea.new"))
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
            SheetActionLabel(title: text("idea.save"), symbol: "checkmark", prominent: true)
          }
          .prominentToolbarAction()
          .disabled(!canSave)
          .accessibilityIdentifier("saveIdea")
        }
      }
    }
    .tint(Theme.accent)
    .storeErrorAlert(strings: text)
    .presentationDetents([.medium, .large])
    .presentationDragIndicator(.visible)
    .onAppear {
      title = initialTitle
      titleFocused = true
    }
  }

  private func save() {
    store.perform {
      try store.add(TaskDraft(title: title, note: note, isInbox: true))
      onSaved()
      dismiss()
    }
  }
}
