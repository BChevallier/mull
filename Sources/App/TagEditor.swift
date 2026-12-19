import JournalCore
import SwiftUI

/// Tags as small chips with ×, an inline field, and suggestions from tags used before.
struct TagEditor: View {
  let journal: Journal
  @Binding var tags: [String]
  @State private var draft = ""

  var body: some View {
    let suggestions = (try? journal.tagSuggestions(for: draft, besides: tags)) ?? []
    VStack(alignment: .leading, spacing: 8) {
      FlowLayout(spacing: 6) {
        ForEach(tags, id: \.self) { tag in
          TagChip(tag: tag) { tags.removeAll { $0 == tag } }
        }
        TextField("Add a tag", text: $draft)
          .textFieldStyle(.plain).font(Theme.sans(13)).frame(width: 110)
          .onSubmit { add(draft) }
      }
      if !draft.isEmpty && !suggestions.isEmpty {
        FlowLayout(spacing: 6) {
          ForEach(suggestions, id: \.self) { suggestion in
            Button(suggestion) { add(suggestion) }
              .buttonStyle(.plain).font(Theme.sans(12)).foregroundStyle(Theme.muted)
              .padding(.horizontal, 9).padding(.vertical, 4)
              .overlay(Capsule().strokeBorder(Theme.line))
          }
        }
      }
    }
  }

  private func add(_ tag: String) {
    let trimmed = tag.trimmingCharacters(in: .whitespaces)
    if !trimmed.isEmpty && !tags.contains(where: { $0.lowercased() == trimmed.lowercased() }) {
      tags.append(trimmed)
    }
    draft = ""
  }
}

/// A tag chip; its × appears on hover and removes with one click (tags are labels).
struct TagChip: View {
  let tag: String
  let remove: () -> Void
  @State private var isHovered = false

  var body: some View {
    HStack(spacing: 2) {
      Text(tag).font(Theme.sans(12)).lineLimit(1).fixedSize()
      RemoveButton(removal: RemovalRule.removalForTag, isHovered: isHovered, action: remove)
        .frame(width: 16, height: 16)
        .accessibilityLabel(Text("Remove tag \(tag)"))
    }
    .padding(.leading, 9).padding(.trailing, 3).padding(.vertical, 2)
    .background(Theme.raised, in: Capsule())
    .onHover { isHovered = $0 }
  }

}
