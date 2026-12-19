import JournalCore
import SwiftUI

/// Month sections of veiled cover cards, newest first, with "Highlights from the past" as the
/// second row. Vertical scrolling only (the parent scrolls).
struct GalleryView: View {
  let journal: Journal
  let filter: MediaType?
  var search: String = ""
  @Binding var selection: LoggedItem.ID?
  let columns: Int
  /// The entry a right-click (a long press on the iPhone) asked to delete, awaiting confirmation.
  @State private var deleting: LoggedItem?
  /// Deleting an entry or adding it to a collection failed: "That didn't work".
  @State private var actionFailed = false
  /// "New Collection…" was chosen for this entry: its name is asked, then the entry goes in.
  @State private var namingFor: LoggedItem.ID?
  @Environment(UndoToasts.self) private var toasts: UndoToasts?

  var body: some View {
    let query = search.trimmingCharacters(in: .whitespaces)
    if query.isEmpty {
      sectionsView
    } else {
      let results = (try? journal.search(query, mediaType: filter)) ?? []
      VStack(alignment: .leading, spacing: 12) {
        Text(results.isEmpty ? "Nothing matches “\(query)”." : "\(results.count) found")
          .font(Theme.sans(15, .semibold)).foregroundStyle(Theme.muted)
        grid(results, in: nil)
      }
    }
  }

  /// The cards of one section (`nil`: the search results). Each card is a scroll target, so
  /// the window can tell which card is at the top and come back to it after a zoom change.
  private func grid(_ items: [LoggedItem], in section: GallerySection.ID?) -> some View {
    LazyVGrid(
      columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: columns),
      alignment: .leading, spacing: 18
    ) {
      ForEach(items) { item in
        Button {
          selection = selection == item.id ? nil : item.id
        } label: {
          ItemCard(item: item, isSelected: selection == item.id)
        }
        .buttonStyle(.plain)
        .contextMenu {
          Menu("Add to Collection", systemImage: "plus") {
            AddToMenuItems(
              journal: journal, subject: .entry(item.id), done: { toasts?.show($0) },
              failed: { actionFailed = true }, newCollection: { namingFor = item.id })
          }
          Button("Delete entry", systemImage: "trash", role: .destructive) { deleting = item }
        }
        .id(LibraryCard(section: section, item: item.id))
      }
    }
    .scrollTargetLayout()
    // An entry has content, so deleting it is confirmed (the removal rule).
    .confirmationDialog(
      Text("Delete this entry? Its reflection and sessions will be lost."),
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
      presenting: deleting
    ) { item in
      Button("Delete entry", role: .destructive) { delete(item) }
    }
    .alert(Text("That didn't work. Please try again."), isPresented: $actionFailed) {}
    .namePrompt(
      "New Collection",
      isPresented: Binding(get: { namingFor != nil }, set: { if !$0 { namingFor = nil } }),
      confirm: "Create"
    ) { name in
      guard let entry = namingFor else { return }
      do {
        toasts?.show(try journal.toggle(.entry(entry), in: try journal.newCollection(named: name)))
      } catch {
        actionFailed = true
      }
    }
  }

  private func delete(_ item: LoggedItem) {
    do {
      try journal.deleteItem(item.id)
      if selection == item.id { selection = nil }
    } catch {
      actionFailed = true
    }
  }

  @ViewBuilder
  private var sectionsView: some View {
    let sections = (try? journal.gallery(columns: columns, mediaType: filter)) ?? []
    if sections.isEmpty {
      VStack(alignment: .leading, spacing: 6) {
        Text("Nothing here yet.").font(Theme.sans(18, .semibold))
        Text("Add the last thing you watched, heard or read.").foregroundStyle(Theme.muted)
      }
      .padding(.top, 30)
    } else {
      LazyVStack(alignment: .leading, spacing: 26) {
        ForEach(sections) { section in
          VStack(alignment: .leading, spacing: 12) {
            heading(for: section)
            grid(section.items, in: section.id)
          }
        }
      }
    }
  }

  @ViewBuilder
  private func heading(for section: GallerySection) -> some View {
    switch section.kind {
    case .month(let month):
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Text(monthName(month)).font(Theme.sans(18, .bold))
        Text(monthMeta(section)).font(Theme.sans(13)).foregroundStyle(Theme.muted)
        Spacer()
      }
      .padding(.bottom, 8)
      .overlay(alignment: .bottom) { Theme.raised.frame(height: 1) }
    case .highlights:
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Text("Highlights from the past").font(Theme.sans(18, .bold)).foregroundStyle(Theme.gold)
        Spacer()
      }
      .padding(.bottom, 8)
      .overlay(alignment: .bottom) { Theme.raised.frame(height: 1) }
    case .monthContinued(let month):
      Text("More from \(monthName(month))").font(Theme.sans(15, .semibold))
        .foregroundStyle(Theme.muted)
    }
  }

  private func monthName(_ month: Date) -> String {
    let sameYear = Calendar.current.isDate(month, equalTo: Date(), toGranularity: .year)
    return sameYear
      ? month.formatted(.dateTime.month(.wide))
      : month.formatted(.dateTime.month(.wide).year())
  }

  private func monthMeta(_ section: GallerySection) -> String {
    let entries = PeopleView.entries(section.totalCount)
    guard section.totalMinutes > 0 else { return entries }
    return "\(entries) · \(Theme.duration(section.totalMinutes))"
  }
}

/// A card in two halves: the cover shown whole on the left (fitted over a blurred copy of
/// itself, never cropped), the text on a plain surface on the right.
struct ItemCard: View {
  let item: LoggedItem
  let isSelected: Bool
  @State private var isHovered = false
  @Environment(\.horizontalSizeClass) private var sizeClass

  var body: some View {
    HStack(spacing: 0) {
      cover
        // Two cards fit side by side on an iPhone only with a narrower cover panel.
        .frame(width: Theme.size(sizeClass == .compact ? 76 : 104))
        .frame(maxHeight: .infinity)
        .clipped()
      text
        .padding(sizeClass == .compact ? 10 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    .frame(maxWidth: .infinity)
    .frame(height: Theme.size(150))
    .background(Theme.surface)
    .clipShape(RoundedRectangle(cornerRadius: 14))
    .overlay {
      RoundedRectangle(cornerRadius: 14)
        .strokeBorder(isSelected ? Theme.gold : .clear, lineWidth: 2)
    }
    .offset(y: isHovered ? -2 : 0)
    .animation(.easeOut(duration: 0.15), value: isHovered)
    .onHover { isHovered = $0 }
    .accessibilityElement(children: .combine)
  }

  private var text: some View {
    VStack(alignment: .leading, spacing: 3) {
      // Side by side when there's room; when the pane squeezes the card, the duration moves under
      // the rating instead of both wrapping a few letters per line.
      // On iPhone always stacked, so every card in the grid looks the same.
      if sizeClass == .compact {
        VStack(alignment: .leading, spacing: 2) {
          status
          duration
        }
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .top, spacing: 6) {
            duration
            Spacer(minLength: 4)
            status
          }
          VStack(alignment: .leading, spacing: 2) {
            status
            duration
          }
        }
      }
      Spacer(minLength: 4)
      if let creator = item.byline {
        Text(creator).font(Theme.sans(12)).foregroundStyle(Theme.muted).lineLimit(1)
      }
      // Ends in "…" instead of being cut off when a narrow card can't fit it.
      FittedTitle(title: item.title, size: 15).lineLimit(3)
        .truncationMode(.tail)
        .minimumScaleFactor(0.85)
        .multilineTextAlignment(.leading)
        .layoutPriority(1)
    }
  }

  @ViewBuilder
  private var duration: some View {
    let parts = [item.place, item.durationMinutes.map(Theme.duration)].compactMap { $0 }
    if !parts.isEmpty {
      Text(verbatim: parts.joined(separator: " · ")).font(Theme.sans(11, .semibold))
        .foregroundStyle(Theme.muted)
        .lineLimit(1).fixedSize()
    }
  }

  @ViewBuilder
  private var status: some View {
    if item.isInProgress {
      Text("In progress").font(Theme.sans(11, .semibold))
        .foregroundStyle(Theme.colour(for: item.mediaType))
        .lineLimit(1).fixedSize()
    } else if item.status == .stopped {
      Text("Stopped").font(Theme.sans(11, .semibold))
        .foregroundStyle(Theme.muted)
        .lineLimit(1).fixedSize()
    } else if let rating = item.rating {
      // The stars carry the media colour, so the type shows without a label.
      Text(Theme.stars(rating)).font(Theme.sans(11)).tracking(1)
        .foregroundStyle(Theme.colour(for: item.mediaType))
        .lineLimit(1).fixedSize()
        .accessibilityLabel(Text("Rated \(rating) out of 5"))
    }
  }

  @ViewBuilder
  private var cover: some View {
    let colour = Theme.colour(for: item.mediaType)
    let fallback = ZStack {
      LinearGradient(
        colors: [colour.opacity(0.9), colour.opacity(0.35)], startPoint: .topLeading,
        endPoint: .bottomTrailing)
      Image(systemName: Self.symbol(for: item.mediaType)).font(Theme.icon(26))
        .foregroundStyle(Theme.background.opacity(0.55))
    }
    if let url = item.coverURL {
      CachedCover(url: url) { image in
        // The panel's size comes from the card (Color.clear), never from the image: a blurred,
        // darkened copy fills it and the real cover sits on top, whole.
        Color.clear
          .overlay {
            // A small, already blurred copy stretched to fill: no blur on every frame.
            if let tiny = CoverStore.shared.backdrop(for: url) {
              Image(decorative: tiny, scale: 1).resizable().interpolation(.high)
                .scaledToFill().overlay(Theme.veil)
            }
          }
          .overlay { image.resizable().scaledToFit() }
          .clipped()
      } placeholder: {
        fallback
      }
    } else {
      fallback
    }
  }

  static func symbol(for type: MediaType?) -> String {
    switch type {
    case .book: "book.closed"
    case .podcastEpisode: "headphones"
    case .video: "play.rectangle"
    case .article: "doc.text"
    case .film: "film"
    case .series: "tv"
    case nil: "questionmark"
    }
  }
}
