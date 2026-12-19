import JournalCore
import SwiftUI

/// The Collections tab: each collection as a card (its cover, name and how far along it is),
/// the last opened first, in two columns when the window is wide. All of them, or with the
/// seal on top switched on, only the finished.
struct CollectionsView: View {
  let journal: Journal
  let collector: Collector
  /// The seal is on: only finished collections show.
  @Binding var onlyFinished: Bool
  /// Opens a collection's wall.
  var open: (UUID) -> Void = { _ in }

  @State private var deleting: CollectionOverview?
  @State private var choosingCover: CoverTarget?
  /// "New Collection" asks for a name.
  @State private var naming = false
  /// The collection whose new name is being asked.
  @State private var renaming: CollectionOverview?
  @AppStorage(OverviewSettings.showsGridKey) private var showsGrid = false
  @Environment(\.horizontalSizeClass) private var sizeClass

  var body: some View {
    let all = (try? journal.collections()) ?? []
    let shown = (try? journal.collections(onlyFinished ? .finished : nil)) ?? []
    VStack(alignment: .leading, spacing: 24) {
      ForEach(collector.failed, id: \.offer) { failed in
        Group {
          switch failed.failure {
          case .nothingToCollect: Text("Nothing clean to collect for \(failed.offer.title).")
          case .unavailable:
            Text("\(failed.offer.title) couldn't be collected. Please try again.")
          }
        }
        .font(Theme.note).foregroundStyle(Theme.gold)
      }
      ForEach(collector.collecting, id: \.self) { offer in
        HStack(spacing: 10) {
          ProgressView().controlSize(.small)
          Text("Collecting \(offer.title)…").foregroundStyle(Theme.muted)
        }
      }
      // Nothing collected yet ("Want to", always there, still empty): say what to do first.
      let isFresh = (try? journal.collectionsAreFresh()) ?? true
      if isFresh && collector.collecting.isEmpty {
        Text("Gather what you want to watch, read or hear, like a playlist.")
          .foregroundStyle(Theme.muted)
      }
      if isFresh {
        HStack {
          Spacer(minLength: 0)
          firstCollectionButton
        }
      } else {
        controls(all)
        if shown.isEmpty {
          Text("Nothing finished yet.").foregroundStyle(Theme.muted)
        }
      }
      // As many columns as fit a whole card: one on iPhone, two in a wide Mac window.
      LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
        ForEach(shown) { collection in
          CollectionCard(
            collection: collection, showsGrid: showsGrid, isCompact: sizeClass == .compact
          )
          .contentShape(Rectangle())
          .onTapGesture { open(collection.id) }
          .accessibilityAddTraits(.isButton)
          .contextMenu {
            Button("Change Cover…") { choosingCover = .collection(collection.id) }
            if !collection.isWantTo {
              Button("Rename…") { renaming = collection }
            }
            if collection.canDelete {
              Button("Delete Collection", role: .destructive) { deleting = collection }
            }
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .namePrompt("New Collection", isPresented: $naming, confirm: "Create") { name in
      if let id = try? journal.newCollection(named: name) { open(id) }
    }
    .namePrompt(
      "Rename Collection",
      isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
      initial: renaming?.title ?? "", confirm: "Rename"
    ) { name in
      if let renaming { try? journal.renameCollection(renaming.id, to: name) }
    }
    .sheet(item: $choosingCover) { target in
      CoverPicker(journal: journal, target: target) { choosingCover = nil }.coverPickerSize()
    }
    .confirmationDialog(
      "Delete this collection?",
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
      titleVisibility: .visible, presenting: deleting
    ) { collection in
      Button("Delete Collection", role: .destructive) {
        try? journal.deleteCollection(collection.id)
        deleting = nil
      }
      Button("Cancel", role: .cancel) { deleting = nil }
    } message: { _ in
      Text("Your entries stay in the journal.")
    }
  }

  /// One column on iPhone; on the Mac as many as fit a whole card.
  private var columns: [GridItem] {
    sizeClass == .compact
      ? [GridItem(.flexible(), alignment: .topLeading)]
      : [GridItem(.adaptive(minimum: Theme.overviewColumn), spacing: 40, alignment: .topLeading)]
  }

  /// A seal: off shows every collection, on only the finished ones.
  private var filterSwitch: some View {
    Button {
      onlyFinished.toggle()
    } label: {
      Image(systemName: onlyFinished ? "checkmark.seal.fill" : "checkmark.seal")
        .font(Theme.icon(20))
        .foregroundStyle(onlyFinished ? Theme.gold : Theme.muted)
        .frame(width: 32, height: 28)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(onlyFinished ? Text("Show all collections") : Text("Show only finished collections"))
    .accessibilityLabel(Text("Only finished"))
    .accessibilityValue(onlyFinished ? Text("On") : Text("Off"))
  }

  /// Makes an empty collection, named first, and opens its wall.
  private var newCollectionButton: some View {
    Button {
      naming = true
    } label: {
      Label("New Collection", systemImage: "plus")
        .font(Theme.sans(13)).foregroundStyle(Theme.muted)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  /// The empty tab's way in: the same, larger, in gold.
  private var firstCollectionButton: some View {
    Button {
      naming = true
    } label: {
      Label("New Collection", systemImage: "plus")
        .font(Theme.sans(14, .semibold)).foregroundStyle(Theme.onGold)
        .padding(.horizontal, 16).padding(.vertical, 9)
        .background(Theme.gold, in: Capsule())
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
  }

  /// The finished filter and the colours of the media these collections are in on the left,
  /// a new collection on the right.
  private func controls(_ collections: [CollectionOverview]) -> some View {
    let media = Set(collections.compactMap(\.medium))
    return HStack(alignment: .top, spacing: 18) {
      FlowLayout(spacing: 18) {
        filterSwitch
        ForEach(MediaType.ordered.filter(media.contains), id: \.self) { type in
          HStack(spacing: 5) {
            Circle().fill(Theme.colour(for: type)).frame(width: 7, height: 7)
            Text(Theme.pluralName(for: type)).lineLimit(1).fixedSize()
          }
          .font(Theme.sans(13)).foregroundStyle(Theme.muted)
          .padding(.vertical, 4)
        }
      }
      Spacer(minLength: 0)
      newCollectionButton.fixedSize()
    }
  }
}

/// The Collections overview's settings, kept on this device.
enum OverviewSettings {
  /// Shows each collection's slots as small squares under its card.
  static let showsGridKey = "overviewShowsGrid"
}

/// A collection on the overview: its cover filling with colour as it progresses, its name, a
/// thin bar and how far along it is. With the setting on, one small square per slot below.
struct CollectionCard: View {
  let collection: CollectionOverview
  var showsGrid = false
  var isCompact = false

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center, spacing: isCompact ? 14 : 18) {
        CollectionCover(
          url: collection.coverURL, fraction: progress.fraction, colour: colour,
          size: Theme.overviewCover(isCompact: isCompact), isReviewed: collection.isReviewed)
        VStack(alignment: .leading, spacing: 8) {
          Text(collection.name).font(Theme.serif(isCompact ? 23 : 28)).lineLimit(2)
          GeometryReader { geometry in
            ZStack(alignment: .leading) {
              Capsule().fill(Theme.unlitSlot)
              Capsule().fill(colour).frame(width: geometry.size.width * progress.fraction)
            }
          }
          .frame(height: 5)
          Text(summary).font(Theme.sans(isCompact ? 13 : 14)).foregroundStyle(Theme.muted)
            .monospacedDigit()
        }
        .frame(maxWidth: Theme.overviewCardText, alignment: .leading)
      }
      if showsGrid {
        LazyVGrid(
          columns: [
            GridItem(
              .adaptive(minimum: Theme.overviewSlot, maximum: Theme.overviewSlot), spacing: 4)
          ], spacing: 4
        ) {
          ForEach(collection.slots) { slot in
            RoundedRectangle(cornerRadius: 3)
              .fill(slot.isLit ? collection.colour(of: slot) : Theme.unlitSlot)
              .frame(width: Theme.overviewSlot, height: Theme.overviewSlot)
          }
        }
        .accessibilityHidden(true)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(Text("\(collection.name), \(summary)"))
  }

  private var progress: CollectionOverview.Progress { collection.progress }

  /// "38 % · 104 h of 270 h" when every slot has a length, else "42 % · 6 of 14". An empty
  /// "Want to" or hand-made collection says how to fill it.
  private var summary: String {
    if collection.isWantTo && progress.of == 0 {
      // Both outside `#if`, so the strings check (a macOS build) sees each.
      #if os(macOS)
        let onMac = true
      #else
        let onMac = false
      #endif
      return onMac
        ? String(localized: "⌥-Return on a search result adds it here.")
        : String(localized: "Hold a search result to add it here.")
    }
    if collection.isHandMade && progress.of == 0 {
      return String(localized: "Add titles with + on a search result.")
    }
    let done =
      progress.isByHours
      ? String(
        localized:
          "\(Theme.duration(progress.litMinutes)) of \(Theme.duration(progress.ofMinutes))")
      : String(localized: "\(progress.lit) of \(progress.of)")
    return String(localized: "\(progress.percent) % · \(done)")
  }

  private var colour: Color { collection.colour }
}

extension CollectionOverview {
  /// Its name as shown: "Want to" in the reader's language.
  var name: String { isWantTo ? String(localized: "Want to") : title }

  /// Its medium's colour: for a list, that of the medium most of its titles share; gold when
  /// it's empty or evenly mixed.
  @MainActor var colour: Color { medium.map { Theme.colour(for: $0) } ?? Theme.gold }

  /// A slot's colour once lit: the collection's, or in a list its own medium's.
  @MainActor func colour(of slot: Slot) -> Color {
    kind == .list ? Theme.colour(for: slot.mediaType) : colour
  }
}

/// The add field's offer: one row that gathers a whole collection.
struct CollectRow: View {
  let offer: CollectionOffer
  var isHighlighted = false

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "square.grid.3x3.fill")
        .foregroundStyle(offer.kind.mediaType.map { Theme.colour(for: $0) } ?? Theme.gold)
        .frame(width: 32)
      VStack(alignment: .leading, spacing: 2) {
        Text(description).font(Theme.rowTitle).lineLimit(1)
        Text("Collect").font(Theme.note).foregroundStyle(Theme.gold)
      }
      Spacer(minLength: 0)
    }
    .padding(8)
    .background(isHighlighted ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: 6))
    .contentShape(Rectangle())
  }

  private var description: String {
    switch offer.kind {
    case .author: String(localized: "Every book by \(offer.title)")
    case .director: String(localized: "Every film by \(offer.title)")
    case .bookSeries: String(localized: "Every book in \(offer.title)")
    case .filmSeries: String(localized: "Every film in \(offer.title)")
    case .podcast, .series: String(localized: "Every episode of \(offer.title)")
    case .list: offer.title
    }
  }
}
