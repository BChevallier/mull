import JournalCore
import SwiftUI

/// Above a wall: grid or list, and in a list, how it is sorted. Both are the collection's own,
/// kept in the journal.
struct WallControls: View {
  let journal: Journal
  let wall: CollectionOverview
  @Environment(\.horizontalSizeClass) private var sizeClass

  var body: some View {
    HStack(spacing: 14) {
      layoutSwitch
      // In grid view the sort button keeps its room, so switching never moves the progress bar.
      Menu {
        Picker(
          "Sort",
          selection: Binding(
            get: { wall.sort }, set: { try? journal.setSort($0, of: wall.id) })
        ) {
          ForEach(SlotSort.allCases, id: \.self) { Text($0.name).tag($0) }
        }
        .pickerStyle(.inline)
      } label: {
        Image(systemName: "arrow.up.arrow.down").font(Theme.icon(15))
          .foregroundStyle(Theme.muted)
      }
      .menuStyle(.button).buttonStyle(.plain).fixedSize()
      .help(Text("Sort by \(wall.sort.name)"))
      .accessibilityLabel(Text("Sort by \(wall.sort.name)"))
      .opacity(wall.layout == .list ? 1 : 0).disabled(wall.layout != .list)
      .accessibilityHidden(wall.layout != .list)
    }
  }
}

extension WallControls {
  /// Grid or list. Mac: a segmented switch in gold. iPhone: two icons in a capsule, the chosen
  /// one gold (the system's segmented control looks dated and grey there).
  @ViewBuilder fileprivate var layoutSwitch: some View {
    let layout = Binding(get: { wall.layout }, set: { try? journal.setLayout($0, of: wall.id) })
    if sizeClass == .compact {
      HStack(spacing: 2) {
        ForEach([WallLayout.grid, .list], id: \.self) { value in
          let isOn = wall.layout == value
          Button {
            layout.wrappedValue = value
          } label: {
            Image(systemName: value == .grid ? "square.grid.2x2" : "list.bullet")
              .font(Theme.icon(14, isOn ? .semibold : .regular))
              .foregroundStyle(isOn ? Theme.background : Theme.muted)
              .frame(width: 34, height: 26)
              .background(isOn ? Theme.gold : .clear, in: Capsule())
              .contentShape(Capsule())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(value == .grid ? Text("Grid") : Text("List"))
          .accessibilityAddTraits(isOn ? .isSelected : [])
        }
      }
      .padding(2)
      .overlay(Capsule().strokeBorder(Theme.line))
    } else {
      Picker("View", selection: layout) {
        Label("Grid", systemImage: "square.grid.2x2").tag(WallLayout.grid)
        Label("List", systemImage: "list.bullet").tag(WallLayout.list)
      }
      .pickerStyle(.segmented).labelStyle(.iconOnly).labelsHidden().fixedSize()
      .tint(Theme.gold)
    }
  }
}

extension SlotSort {
  var name: String {
    switch self {
    case .collection: String(localized: "Collection order")
    case .dateLogged: String(localized: "Date logged")
    case .rating: String(localized: "Rating")
    }
  }
}

/// A slot as a row of its wall's list: number or place, a square lit in the collection's
/// colour (grey before), title, year, length, stars, date logged. On iPhone the details go on
/// a second line. VoiceOver reads it like a card.
struct SlotRow: View {
  let slot: CollectionOverview.Slot
  let colour: Color
  let isCompact: Bool
  let isSelected: Bool
  @Environment(\.marksLitWithoutColour) private var withoutColour

  var body: some View {
    HStack(spacing: Theme.size(12)) {
      Text(verbatim: slot.badge?.text ?? "")
        .font(Theme.sans(13, .semibold).monospacedDigit()).foregroundStyle(Theme.faint)
        .lineLimit(1).frame(width: Theme.size(isCompact ? 48 : 60), alignment: .leading)
      RoundedRectangle(cornerRadius: Theme.size(2))
        .fill(slot.isLit ? colour : Theme.unlitSlot)
        .frame(width: Theme.overviewSlot, height: Theme.overviewSlot)
        .overlay {
          if slot.hasTakeaway {
            RoundedRectangle(cornerRadius: Theme.size(2))
              .strokeBorder(Theme.gold, lineWidth: Theme.size(1.5))
          }
          if withoutColour && slot.isLit {
            Image(systemName: "checkmark").font(
              .system(size: Theme.overviewSlot * 0.6, weight: .bold)
            )
            .foregroundStyle(Theme.background).accessibilityHidden(true)
          }
        }
      if isCompact {
        VStack(alignment: .leading, spacing: Theme.size(3)) {
          title
          HStack(spacing: Theme.size(8)) {
            Text(verbatim: details.joined(separator: " · "))
              .font(Theme.sans(13)).foregroundStyle(Theme.muted).monospacedDigit()
              .lineLimit(1).minimumScaleFactor(0.8)
            RatingStars(rating: slot.rating)
          }
        }
        Spacer(minLength: 0)
      } else {
        title.frame(maxWidth: .infinity, alignment: .leading)
        column(slot.year.map { "\($0)" }, width: 48)
        column(slot.durationMinutes.map(Theme.duration), width: 70)
        // Holds its width when unrated, so the columns stay aligned.
        Color.clear.frame(width: Theme.size(70), height: 1)
          .overlay(alignment: .leading) { RatingStars(rating: slot.rating) }
        column(slot.loggedAt.map(Self.date), width: 104)
      }
    }
    .padding(.vertical, Theme.size(isCompact ? 9 : 7))
    .padding(.horizontal, Theme.size(8))
    .background(
      RoundedRectangle(cornerRadius: Theme.size(6))
        .fill(isSelected ? Theme.raised : .clear)
    )
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      Text(slot.badge.map { "\($0.spoken(for: slot.mediaType)), \(slot.title)" } ?? slot.title)
    )
    .accessibilityValue(Text(accessibilityValue))
    .accessibilityAddTraits(.isButton)
  }

  private var title: some View {
    Text(verbatim: slot.title)
      .font(Theme.sans(16, .medium)).lineLimit(1).truncationMode(.tail)
      .foregroundStyle(slot.isLit ? Theme.ink : Theme.muted)
  }

  /// Year, length and date logged, for iPhone's second line.
  private var details: [String] {
    [
      slot.year.map { "\($0)" }, slot.durationMinutes.map(Theme.duration),
      slot.loggedAt.map(Self.date),
    ]
    .compactMap { $0 }
  }

  private func column(_ text: String?, width: CGFloat) -> some View {
    Text(verbatim: text ?? "")
      .font(Theme.sans(14)).foregroundStyle(Theme.muted).monospacedDigit().lineLimit(1)
      .frame(width: Theme.size(width), alignment: .leading)
  }

  private static func date(_ date: Date) -> String {
    date.formatted(.dateTime.day().month(.abbreviated).year())
  }

  /// "logged 3 Dec 2026, Rated 4 out of 5".
  private var accessibilityValue: String {
    var parts = [
      slot.loggedAt.map { String(localized: "logged \(Self.date($0))") }
        ?? String(localized: "not logged")
    ]
    if slot.hasTakeaway { parts.append(String(localized: "with a takeaway")) }
    if let year = slot.year { parts.append("\(year)") }
    if let minutes = slot.durationMinutes { parts.append(Theme.duration(minutes)) }
    if let rating = slot.rating { parts.append(String(localized: "Rated \(rating) out of 5")) }
    return parts.joined(separator: ", ")
  }
}
