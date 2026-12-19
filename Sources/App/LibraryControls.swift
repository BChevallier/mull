import JournalCore
import SwiftUI

/// Hours of content this year, split by medium. The legend doubles as the media filter.
struct HoursBar: View {
  /// iPhone shows the bar and the legend on separate rows.
  enum Part { case all, bar, legend }

  let journal: Journal
  @Binding var filter: MediaType?
  var part: Part = .all

  var body: some View {
    let minutes = (try? journal.minutesByMedia(inYearOf: Date())) ?? [:]
    let total = minutes.values.reduce(0, +)
    Group {
      switch part {
      case .bar:
        HStack(spacing: 12) {
          // Shrinks on a zoomed iPhone.
          bar(minutes, total: total).frame(minWidth: 40, maxWidth: 150)
          summary(total).lineLimit(1).fixedSize()
        }
      case .legend:
        legend(minutes)
      case .all:
        full(minutes, total: total)
      }
    }
    .font(Theme.sans(13))
    .foregroundStyle(Theme.muted)
  }

  private func full(_ minutes: [MediaType: Int], total: Int) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 14) {
        bar(minutes, total: total).frame(width: 220)
        summary(total)
        legend(minutes)
      }
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 12) {
          bar(minutes, total: total).frame(width: 160)
          summary(total)
        }
        legend(minutes)
      }
    }
  }

  private func bar(_ minutes: [MediaType: Int], total: Int) -> some View {
    GeometryReader { geometry in
      HStack(spacing: 2) {
        if total == 0 {
          Capsule().fill(Theme.raised)
        } else {
          ForEach(MediaType.ordered, id: \.self) { type in
            if let value = minutes[type], value > 0 {
              Rectangle().fill(Theme.colour(for: type))
                .frame(width: max(2, geometry.size.width * CGFloat(value) / CGFloat(total)))
            }
          }
        }
      }
      .clipShape(Capsule())
    }
    .frame(height: 6)
  }

  private func summary(_ total: Int) -> some View {
    Text("\(Theme.duration(total)) this year")
  }

  private func legend(_ minutes: [MediaType: Int]) -> some View {
    // Six media don't fit one iPhone line: the legend wraps.
    FlowLayout(spacing: 12) {
      ForEach(MediaType.ordered, id: \.self) { type in
        let isOn = filter == type
        Button {
          filter = isOn ? nil : type
        } label: {
          HStack(spacing: 5) {
            Circle().fill(Theme.colour(for: type)).frame(width: 7, height: 7)
            Text(Theme.pluralName(for: type)).lineLimit(1).fixedSize()
          }
          .foregroundStyle(isOn ? Theme.ink : (filter == nil ? Theme.muted : Theme.faint))
          .padding(.vertical, 4)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
      }
    }
  }
}

/// Items parked with "Later", fading over 7 days. Hidden when empty; never a backlog.
struct SavedForLaterStrip: View {
  let journal: Journal
  @Binding var selection: LoggedItem.ID?

  var body: some View {
    let saved = (try? journal.savedForLater()) ?? []
    if !saved.isEmpty {
      HStack(spacing: 10) {
        Text("Saved for later").font(Theme.sans(13)).foregroundStyle(Theme.faint).fixedSize()
        // The chips keep their titles and scroll sideways when they don't all fit.
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 10) {
            ForEach(saved) { entry in
              Button {
                selection = entry.item.id
              } label: {
                HStack(spacing: 6) {
                  Circle().fill(Theme.colour(for: entry.item.mediaType)).frame(width: 7, height: 7)
                  Text(entry.item.title).font(Theme.sans(13)).lineLimit(1).fixedSize()
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Theme.surface, in: Capsule())
                .opacity(entry.opacity)
              }
              .buttonStyle(.plain)
              // Long-press (right-click on a Mac) to take it back out.
              .contextMenu {
                Button("Remove from Saved for later", systemImage: "minus.circle") {
                  try? journal.unsaveForLater(entry.item.id)
                }
              }
            }
          }
        }
      }
    }
  }
}

/// "Search your library": title, creator, tags and what you wrote.
struct LibrarySearchField: View {
  @Binding var text: String
  @Binding var isOpen: Bool
  /// iPhone: open, it takes the whole row instead of 220 pt.
  var fillsRow = false
  @FocusState private var isFocused: Bool

  private static let closedWidth: CGFloat = 32
  private static let openWidth: CGFloat = 220
  private static let motion = Animation.spring(response: 0.32, dampingFraction: 0.86)

  // One capsule whose width animates from the icon (32 pt) to the field (220 pt), growing to
  // the left; the text field fades in once there's room.
  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass").font(Theme.icon(isOpen ? 12 : 14))
        .foregroundStyle(isOpen ? Theme.faint : Theme.muted)
        .frame(width: isOpen ? 16 : Self.closedWidth)
      if isOpen {
        TextField("Search your library", text: $text)
          .textFieldStyle(.plain).font(Theme.sans(13))
          .focused($isFocused)
          .transition(.opacity)
          .onKeyPress(.escape) {
            text = ""
            isFocused = false
            withAnimation(Self.motion) { isOpen = false }
            return .handled
          }
          // Focus once the field exists, so the cursor lands in it right after the click.
          .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { isFocused = true } }
        if !text.isEmpty {
          // Clearing a search loses nothing, so it's always one click (no hold).
          Button {
            text = ""
          } label: {
            Image(systemName: "xmark.circle.fill").font(Theme.icon(12))
          }
          .buttonStyle(.plain).foregroundStyle(Theme.faint)
          .accessibilityLabel(Text("Clear search"))
        }
      }
    }
    .padding(.horizontal, isOpen ? 10 : 0)
    .frame(width: openWidth, height: 32, alignment: .leading)
    .frame(maxWidth: isOpen && fillsRow ? .infinity : nil, alignment: .trailing)
    .background(Theme.surface, in: Capsule())
    .clipShape(Capsule())
    .contentShape(Capsule())
    .onTapGesture { open() }
    .help(Text("Search your library (⌘F)"))
    .accessibilityLabel(isOpen ? Text("") : Text("Search your library"))
    .accessibilityAddTraits(isOpen ? [] : .isButton)
    .accessibilityAction { open() }
    // ⌘F opens (or refocuses) the search from anywhere in the window.
    .background {
      Button("", action: open).keyboardShortcut("f", modifiers: .command).hidden()
    }
    .onChange(of: isFocused) { closeIfEmpty() }
    .onChange(of: text) { closeIfEmpty() }
  }

  private var openWidth: CGFloat? {
    guard isOpen else { return Self.closedWidth }
    return fillsRow ? nil : Self.openWidth
  }

  private func open() {
    if isOpen {
      isFocused = true
    } else {
      withAnimation(Self.motion) { isOpen = true }
    }
  }

  /// Back to the icon once it's empty and no longer focused.
  private func closeIfEmpty() {
    if !LibrarySearchRule.staysOpen(text: text, isFocused: isFocused) {
      withAnimation(Self.motion) { isOpen = false }
    }
  }
}

/// The dice: opens a random entry to reread, like Obsidian's "Open random note". Hidden while
/// the journal is empty.
struct RandomEntryButton: View {
  let journal: Journal
  @Binding var selection: LoggedItem.ID?

  var body: some View {
    if !((try? journal.items()) ?? []).isEmpty {
      Button {
        if let entry = try? journal.randomEntry(excluding: selection) { selection = entry.id }
      } label: {
        Image(systemName: "dice").font(Theme.icon(14))
          .foregroundStyle(Theme.muted)
          .frame(width: 32, height: 32)
          .background(Theme.surface, in: Capsule())
          .contentShape(Rectangle().inset(by: -InputStyle.current.removeHitOutset))
      }
      .buttonStyle(.plain)
      .help(Text("Open a random entry"))
      .accessibilityLabel(Text("Open a random entry"))
    }
  }
}
