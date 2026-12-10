import SwiftUI
import TaskomaticCore

/// Long-press actions shared by every task list: edit the next action, toggle the weekly
/// priority, or open the full editor.
struct TaskContextMenu: ViewModifier {
  let item: TaskItem
  let strings: AppStrings
  let editNextAction: () -> Void
  let edit: () -> Void
  @Environment(TaskStore.self) private var store

  func body(content: Content) -> some View {
    content.contextMenu {
      if item.completedAt == nil || item.isActive(at: .now, calendar: .current) {
        Button {
          editNextAction()
        } label: {
          Label(
            strings(item.nextAction.isEmpty ? "nextAction.add" : "nextAction.edit"),
            systemImage: "arrow.turn.down.right")
        }
        if !item.isInbox {
          let isPriority = item.isPriority(at: .now, calendar: .current)
          Button {
            store.perform { try store.setPriority(id: item.id, !isPriority) }
          } label: {
            Label(
              strings(isPriority ? "priority.remove" : "priority.add"),
              systemImage: isPriority ? "star.slash" : "star")
          }
        }
      }
      Button(action: edit) { Label(strings("editor.edit"), systemImage: "square.and.pencil") }
    }
  }
}

/// A one-field alert to change a task's next action without opening the editor.
struct NextActionPrompt: ViewModifier {
  @Binding var item: TaskItem?
  let strings: AppStrings
  @State private var text = ""
  @Environment(TaskStore.self) private var store

  func body(content: Content) -> some View {
    content
      .alert(
        strings("nextAction.title"),
        isPresented: Binding(get: { item != nil }, set: { if !$0 { item = nil } })
      ) {
        TextField(strings("nextAction.placeholder"), text: $text)
          .accessibilityIdentifier("nextActionField")
        Button(strings("editor.save")) {
          if let item { store.perform { try store.setNextAction(id: item.id, text) } }
          item = nil
        }
        .accessibilityIdentifier("saveNextAction")
        Button(strings("cancel"), role: .cancel) { item = nil }
      } message: {
        Text(item.map { strings("nextAction.message", $0.title) } ?? "")
      }
      .onChange(of: item?.id) { _, _ in text = item?.nextAction ?? "" }
  }
}

/// Shows a failed store operation inside a sheet, where the home screen's alert cannot appear.
struct StoreErrorAlert: ViewModifier {
  let strings: AppStrings
  @Environment(TaskStore.self) private var store

  func body(content: Content) -> some View {
    content.alert(
      strings("error.title"),
      isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })
    ) {
      Button(strings("done")) { store.error = nil }
    } message: {
      Text(
        strings(
          store.error as? TaskStore.StoreError == .tooManyPriorities
            ? "priority.limit" : "error.save"))
    }
  }
}

extension View {
  func storeErrorAlert(strings: AppStrings) -> some View {
    modifier(StoreErrorAlert(strings: strings))
  }

  func taskContextMenu(
    _ item: TaskItem, strings: AppStrings, editNextAction: @escaping () -> Void,
    edit: @escaping () -> Void
  ) -> some View {
    modifier(
      TaskContextMenu(item: item, strings: strings, editNextAction: editNextAction, edit: edit))
  }

  func nextActionPrompt(_ item: Binding<TaskItem?>, strings: AppStrings) -> some View {
    modifier(NextActionPrompt(item: item, strings: strings))
  }

  /// A list row that renders its own content on the page background, without row chrome.
  func plainListRow() -> some View {
    listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
  }

  /// The shared look of task rows in plain lists.
  func taskListRowStyle() -> some View {
    listRowInsets(EdgeInsets())
      .listRowSeparatorTint(Theme.line)
      .alignmentGuide(.listRowSeparatorLeading) { _ in 55 }
  }
}

/// Sorts active tasks: weekly priorities, then by due date, then by creation.
enum TaskOrdering {
  static func active(_ items: [TaskItem], now: Date) -> [TaskItem] {
    items.sorted { lhs, rhs in
      let lp = lhs.isPriority(at: now, calendar: .current)
      let rp = rhs.isPriority(at: now, calendar: .current)
      if lp != rp { return lp }
      switch (lhs.dueDate, rhs.dueDate) {
      case let (l?, r?) where l != r: return l < r
      case (.some, nil): return true
      case (nil, .some): return false
      default: return lhs.createdAt < rhs.createdAt
      }
    }
  }
}

/// The task editor as presented from any screen, with optional prefilled values.
struct EditorPresentation: Identifiable {
  let id = UUID()
  var item: TaskItem? = nil
  var initialTitle = ""
  var domainID: UUID? = nil
  var isInbox = false
}
