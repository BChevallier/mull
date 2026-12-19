import JournalCore
import SwiftUI

/// Takes focus off any text field, closing a search field's results.
enum TextFocus {
  static func clear() {
    #if os(macOS)
      // On a Mac, clicking empty space doesn't unfocus a text field by itself.
      NSApp.keyWindow?.makeFirstResponder(nil)
    #else
      // Nor does tapping it on an iPhone: the keyboard stays up until told to go.
      UIApplication.shared.sendAction(
        #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    #endif
  }
}

/// 1–5 gold stars. Tapping the current rating clears it.
struct RatingPicker: View {
  @Binding var rating: Int?

  var body: some View {
    HStack(spacing: 6) {
      ForEach(Reflection.ratingRange, id: \.self) { value in
        Button {
          rating = rating == value ? nil : value
        } label: {
          Text(verbatim: "★").font(Theme.icon(24))
            .foregroundStyle(value <= (rating ?? 0) ? Theme.gold : Theme.raised)
            .frame(width: 30, height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Rate \(value) out of 5"))
      }
    }
  }
}

/// A rating as small gold stars (a row's end, under a card); nothing when not rated.
struct RatingStars: View {
  let rating: Int?
  var font = Theme.sans(11)
  /// On a cover: a deeper, solid gold with a dark edge, so the stars hold against any picture.
  var onCover = false

  var body: some View {
    if let rating {
      Text(verbatim: Theme.stars(rating)).font(font)
        .foregroundStyle(onCover ? Theme.coverStars : Theme.gold.opacity(0.8)).fixedSize()
        .shadow(color: onCover ? Theme.coverStarsEdge : .clear, radius: 1, y: 0.5)
    }
  }
}

struct GoldButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(Theme.sans(15, .semibold))
      .padding(.horizontal, 26)
      .frame(minHeight: 44)
      .foregroundStyle(Theme.onGold)
      .background(Theme.gold, in: Capsule())
      .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.35)
      .contentShape(Capsule())
  }
}

/// "Finished · In progress · Stopped". Finishing or stopping moves the item to today.
struct ProgressSwitch: View {
  let journal: Journal
  let item: LoggedItem

  var body: some View {
    HStack(spacing: 4) {
      option("Finished", isOn: item.status == .finished) { set(.finished) }
      option("In progress", isOn: item.status == .inProgress) { set(.inProgress) }
      option("Stopped", isOn: item.status == .stopped) { set(.stopped) }
    }
    .padding(3)
    .background(Theme.background, in: Capsule())
  }

  private func option(_ title: LocalizedStringKey, isOn: Bool, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Text(title).font(Theme.sans(13, .medium))
        .padding(.horizontal, 12).padding(.vertical, 5)
        .foregroundStyle(isOn ? Theme.onGold : Theme.muted)
        .background(isOn ? Theme.gold : .clear, in: Capsule())
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }

  private func set(_ status: ItemStatus) {
    try? journal.setStatus(item.id, status)
  }
}

/// Text that turns into a field on double-click. Enter confirms, Esc cancels.
struct EditableText: View {
  let value: String
  let placeholder: String
  let font: Font
  let commit: (String) -> Void
  @State private var draft: String?
  @FocusState private var isFocused: Bool

  var body: some View {
    if let editing = draft {
      TextField(placeholder, text: Binding(get: { editing }, set: { draft = $0 }))
        .textFieldStyle(.plain)
        .font(font)
        .focused($isFocused)
        .onAppear { isFocused = true }
        .onSubmit {
          commit(editing)
          draft = nil
        }
        .onKeyPress(.escape) {
          draft = nil
          return .handled
        }
        .onChange(of: isFocused) { if !isFocused { draft = nil } }
    } else {
      Text(value.isEmpty ? placeholder : value)
        .font(font)
        .lineLimit(3)
        .opacity(value.isEmpty ? 0.6 : 1)
        .onTapGesture(count: InputStyle.current.tapsToEdit) { draft = value }
        .accessibilityAction(named: Text("Edit")) { draft = value }
        .help(Text("Double-click to edit"))
    }
  }
}

/// One choice among a few, as a capsule: filled in ink when on, outlined when off (Stats'
/// periods, the overview's Unfinished/Finished on iPhone).
struct ChoiceChip: View {
  let title: Text
  let isOn: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) { title }
      .buttonStyle(.plain).font(Theme.sans(13, isOn ? .semibold : .regular))
      .fixedSize()
      .padding(.horizontal, 13).padding(.vertical, 6)
      .foregroundStyle(isOn ? Theme.background : Theme.muted)
      .background(isOn ? Theme.ink : .clear, in: Capsule())
      .overlay(Capsule().strokeBorder(isOn ? .clear : Theme.line))
      .contentShape(Capsule())
      .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}
