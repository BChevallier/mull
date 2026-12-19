import JournalCore
import SwiftUI

/// The "Add to…" menu's items, for a search result or a Library entry: the last used collection
/// on top, then "Want to", then the rest by name, then "New Collection…". Those holding the
/// title already are ticked; choosing one takes it out again (Music's behaviour).
struct AddToMenuItems: View {
  let journal: Journal
  let subject: AddSubject
  /// What choosing a collection did, for "Added to … · Undo".
  var done: (SlotAddition) -> Void = { _ in }
  var failed: () -> Void = {}
  /// "New Collection…" was chosen: ask for its name (`namePrompt`).
  let newCollection: () -> Void

  var body: some View {
    ForEach((try? journal.addTargets(for: subject)) ?? []) { item in
      Toggle(
        item.isWantTo ? String(localized: "Want to") : item.title,
        isOn: Binding(get: { item.holds }, set: { _ in choose(item) }))
    }
    Divider()
    Button("New Collection…", action: newCollection)
  }

  private func choose(_ item: AddMenuItem) {
    do {
      done(try journal.toggle(subject, in: item.id))
    } catch {
      failed()
    }
  }
}

extension View {
  /// Asks for a collection's name in an alert: `confirm` gets what was typed, starting from
  /// `initial`. Nothing happens on Cancel or a blank name.
  func namePrompt(
    _ title: LocalizedStringKey, isPresented: Binding<Bool>, initial: String = "",
    confirm: LocalizedStringKey, action: @escaping (String) -> Void
  ) -> some View {
    modifier(
      NamePrompt(
        title: title, isPresented: isPresented, initial: initial, confirm: confirm,
        action: action))
  }
}

private struct NamePrompt: ViewModifier {
  let title: LocalizedStringKey
  @Binding var isPresented: Bool
  let initial: String
  let confirm: LocalizedStringKey
  let action: (String) -> Void
  @State private var name = ""

  func body(content: Content) -> some View {
    content
      .alert(Text(title), isPresented: $isPresented) {
        TextField("Name", text: $name)
        Button(confirm) { action(name) }
          .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        Button("Cancel", role: .cancel) {}
      }
      .onChange(of: isPresented) { if isPresented { name = initial } }
  }
}
