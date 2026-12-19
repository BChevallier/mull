import JournalCore
import SwiftUI

/// The header tabs.
enum AppTab {
  case library, collections, people, stats
}

/// Where a window is: its tab, the open wall, the selected entry and voice, the library's
/// filter and search. Owned by the window's root, so it outlives the rebuild a zoom change makes
/// (⌘+ used to drop you back in the Library).
@Observable final class Navigation {
  var tab: AppTab = .library
  /// Opening another wall, or closing it, starts the next one at the top with no panel.
  var openWall: UUID? {
    didSet { if openWall != oldValue { wallPlace = WallPlace() } }
  }
  var wallPlace = WallPlace()
  /// The Library's first card in view, to come back to after a zoom change.
  var libraryTop: LibraryCard?
  var selection: LoggedItem.ID?
  var selectedPerson: String?
  var filter: MediaType?
  /// The Collections tab shows every collection, or only the finished (its seal on).
  var onlyFinished = false
  var searchText = ""
  var isSearchOpen = false
  var showsTemplates = false

  init(tab: AppTab = .library, selection: LoggedItem.ID? = nil) {
    self.tab = tab
    self.selection = selection
  }
}

/// Where the open wall is: its chosen slot (panel open) and the slot at the top of the scroll.
/// Observable per property, so scrolling (which moves `top`) doesn't redraw the whole wall.
@Observable final class WallPlace {
  var selected: UUID?
  var top: UUID?

  init(selected: UUID? = nil) {
    self.selected = selected
  }
}

/// A card in the Library. An entry can show twice (in its month and in the highlights row), so
/// its section is part of it.
struct LibraryCard: Hashable {
  let section: GallerySection.ID?
  let item: LoggedItem.ID
}

/// The main screen: a greeting and the add field, the hours bar, then the gallery
/// in month sections. The reflection pane slides in from the right (a sheet on iPhone).
struct ContentView: View {
  let journal: Journal
  var lookup: Lookup?
  @Bindable var navigation: Navigation
  /// Gathers the collections chosen in the add field (the window's, kept across zooms).
  let collector: Collector
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.scenePhase) private var scenePhase
  @State private var scrollPosition = ScrollPosition(idType: LibraryCard.self)
  /// The Library card that was at the top when this window was built (after a zoom change), to
  /// scroll back to; until then the scroll doesn't overwrite `navigation.libraryTop`.
  @State private var restoringLibrary: LibraryCard?
  /// An open wall has faded in over the Collections overview, which isn't drawn meanwhile.
  @State private var wallCovers: Bool
  /// "Added to … · Undo" for the Library's "Add to…" menus.
  @State private var toasts = UndoToasts()
  /// The page has scrolled under the window's title strip (Mac): the top bar shows.
  @State private var isUnderStrip = false
  /// The pointer's distance from the window's top edge, `nil` when it's outside the page.
  @State private var pointerY: CGFloat?

  private var isCompact: Bool { sizeClass == .compact }
  private var tab: AppTab {
    get { navigation.tab }
    nonmutating set { navigation.tab = newValue }
  }
  private var openWall: UUID? {
    get { navigation.openWall }
    nonmutating set { navigation.openWall = newValue }
  }
  private var selection: LoggedItem.ID? {
    get { navigation.selection }
    nonmutating set { navigation.selection = newValue }
  }
  private var filter: MediaType? {
    get { navigation.filter }
    nonmutating set { navigation.filter = newValue }
  }
  private var searchText: String {
    get { navigation.searchText }
    nonmutating set { navigation.searchText = newValue }
  }
  private var isSearchOpen: Bool {
    get { navigation.isSearchOpen }
    nonmutating set { navigation.isSearchOpen = newValue }
  }
  private var showsTemplates: Bool {
    get { navigation.showsTemplates }
    nonmutating set { navigation.showsTemplates = newValue }
  }
  private var selectedPerson: String? {
    get { navigation.selectedPerson }
    nonmutating set { navigation.selectedPerson = newValue }
  }

  init(
    journal: Journal, lookup: Lookup? = nil, navigation: Navigation = Navigation(),
    collector: Collector? = nil
  ) {
    self.journal = journal
    self.lookup = lookup
    self.navigation = navigation
    self.collector = collector ?? Collector(journal: journal)
    _restoringLibrary = State(initialValue: navigation.libraryTop)
    _wallCovers = State(initialValue: navigation.openWall != nil)
  }

  var body: some View {
    GeometryReader { geometry in
      let strip = titleStrip(geometry)
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          header
          // Not drawn while an open wall covers it: it would be worked out again on every
          // change made on the wall. The wall was just opened, so it's first when it comes back.
          if tab == .collections && !wallCovers {
            CollectionsView(
              journal: journal, collector: collector, onlyFinished: $navigation.onlyFinished
            ) { id in
              try? journal.markOpened(id)
              withAnimation(.easeOut(duration: 0.2)) { openWall = id }
            }
          } else if tab == .stats {
            StatsView(journal: journal) { name in
              tab = .people
              selectedPerson = name
            }
          } else if tab == .people {
            PeopleView(
              journal: journal, columns: columns(for: geometry.size.width - paneWidth),
              selection: $navigation.selectedPerson)
          } else {
            if isCompact {
              // iPhone: bar, search and dice on one row (the open search takes the whole row),
              // the legend on its own row underneath so it never gets squeezed.
              VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                  if !isSearchOpen {
                    HoursBar(journal: journal, filter: $navigation.filter, part: .bar)
                    Spacer(minLength: 0)
                  }
                  LibrarySearchField(
                    text: $navigation.searchText, isOpen: $navigation.isSearchOpen, fillsRow: true)
                  if !isSearchOpen {
                    RandomEntryButton(journal: journal, selection: $navigation.selection)
                  }
                }
                HoursBar(journal: journal, filter: $navigation.filter, part: .legend)
              }
            } else {
              HStack(alignment: .center, spacing: 16) {
                HoursBar(journal: journal, filter: $navigation.filter)
                Spacer(minLength: 0)
                LibrarySearchField(text: $navigation.searchText, isOpen: $navigation.isSearchOpen)
                RandomEntryButton(journal: journal, selection: $navigation.selection)
              }
            }
            GalleryView(
              journal: journal, filter: filter, search: searchText,
              selection: $navigation.selection,
              columns: columns(for: geometry.size.width - paneWidth))
          }
        }
        .padding(.horizontal, isCompact ? 18 : 40)
        .padding(.top, topInset(strip: strip))
        .padding(.bottom, 40)
        // The gallery makes room for the pane. It reflows in one step (only the pane slides);
        // animating the reflow made every title re-wrap frame by frame.
        .padding(.trailing, paneWidth)
        // A click on empty space (not a card, field or button) closes the open pane.
        .frame(
          maxWidth: .infinity, minHeight: geometry.size.height + strip, alignment: .topLeading
        )
        .contentShape(Rectangle())
        .onTapGesture { closePanes() }
      }
      // Scrolling keeps the field focused so its results stay open and can be scrolled through;
      // dragging down into the keyboard (or tapping outside) puts it away.
      .scrollDismissesKeyboard(.interactively)
      .scrollPosition($scrollPosition)
      .onScrollTargetVisibilityChange(idType: LibraryCard.self, threshold: 0.5) { visible in
        // Opening a pane reflows the gallery, which reports no cards in view for a moment:
        // keep the last card seen rather than forget where the Library was.
        guard restoringLibrary == nil, tab == .library, let top = visible.first else { return }
        navigation.libraryTop = top
      }
      .onScrollGeometryChange(for: Bool.self) { scroll in
        TopBarLayout.showsBar(scrolled: scroll.contentOffset.y + scroll.contentInsets.top)
      } action: { _, under in
        isUnderStrip = under
      }
      #if os(macOS)
        // The page runs up under the title strip, starting below it (`topInset`), and mull's
        // own bar covers the strip once the page scrolls under it, in place of the system's.
        .ignoresSafeArea(.container, edges: .top)
        .scrollEdgeEffectHidden(true, for: .top)
        .overlay(alignment: .top) {
          TopBar(
            height: strip,
            isShown: TopBarLayout.showsBar(
              scrolled: isUnderStrip ? .infinity : 0, pointer: pointerY, strip: strip))
        }
        // Where the pointer is, for the bar (hover only: clicks go through as before).
        .onContinuousHover(coordinateSpace: .local) { phase in
          switch phase {
          case .active(let location): pointerY = location.y
          case .ended: pointerY = nil
          }
        }
      #endif
      // Once the window has its width (the columns depend on it), go back to that card.
      .task(id: geometry.size.width) {
        guard geometry.size.width > 0, let card = restoringLibrary else { return }
        await Task.yield()
        if tab == .library {
          // The Library builds its months lazily: the card's month first, so it exists, then
          // the card itself.
          if let section = card.section {
            scrollPosition.scrollTo(id: section, anchor: .top)
            await Task.yield()
          }
          scrollPosition.scrollTo(id: card, anchor: .top)
        }
        restoringLibrary = nil
      }
    }
    .background(Theme.background)
    .background(Theme.glow)
    // The overview goes once the wall has faded in over it, and is back as the wall closes.
    .onChange(of: openWall) { _, wall in
      guard wall != nil else {
        wallCovers = false
        return
      }
      Task {
        try? await Task.sleep(for: .milliseconds(250))
        if openWall != nil { wallCovers = true }
      }
    }
    .overlay {
      if let openWall {
        WallView(
          journal: journal, collectionID: openWall, lookup: lookup, place: navigation.wallPlace,
          close: { withAnimation(.easeOut(duration: 0.2)) { self.openWall = nil } }
        )
        .transition(.opacity)
      }
    }
    .foregroundStyle(Theme.ink)
    .font(Theme.sans(15))
    .preferredColorScheme(.dark)
    .overlay(alignment: .trailing) {
      // Only the pane animates; the gallery underneath stays still.
      ZStack(alignment: .trailing) {
        if !isCompact, tab == .library, let item = selectedItem {
          ReflectionPane(journal: journal, item: item) { selection = nil }
            .id(item.id)
            .frame(width: Theme.paneWidth)
            .transition(.move(edge: .trailing))
        }
        if !isCompact, tab == .people, let person = currentPerson {
          PersonPane(
            journal: journal, person: person,
            rename: { rename(person.name, to: $0) },
            close: { selectedPerson = nil },
            open: open
          )
          .id(person.name)
          .frame(width: Theme.paneWidth)
          .transition(.move(edge: .trailing))
        }
      }
      .animation(.easeOut(duration: 0.2), value: selection != nil)
      .animation(.easeOut(duration: 0.2), value: selectedPerson != nil)
    }
    .overlay {
      // Templates float over the window; clicking the dimmed area around them closes them.
      if showsTemplates, !isCompact {
        ZStack {
          Theme.scrim.ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { showsTemplates = false }
          TemplatesView(journal: journal) { showsTemplates = false }
            .frame(maxWidth: 960, maxHeight: 720)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .shadow(color: Theme.scrim, radius: 40)
            .padding(40)
        }
        .transition(.opacity)
      }
    }
    .animation(.easeOut(duration: 0.15), value: showsTemplates)
    .undoToasts(toasts, journal: journal)
    // The Safari extension writes to the same journal: re-read it when the app comes forward.
    .onChange(of: scenePhase) { if scenePhase == .active { journal.refresh() } }
    // mull://item/<id> (Safari's "Open in app") opens that entry's pane.
    .onOpenURL { url in
      guard let id = AppLink.itemID(in: url) else { return }
      journal.refresh()
      tab = .library
      selection = id
    }
    .sheet(isPresented: compactPersonBinding) {
      if let person = currentPerson {
        PersonPane(
          journal: journal, person: person,
          rename: { rename(person.name, to: $0) },
          close: { selectedPerson = nil }, open: open)
      }
    }
    // A restored backup can bring other colours.
    .onChange(of: (try? journal.mediaColours()) ?? [:]) { _, _ in
      MediaColourState.shared.load(from: journal)
    }
    .sheet(isPresented: compactTemplatesBinding) {
      TemplatesView(journal: journal) { showsTemplates = false }
    }
    .task {
      MediaColourState.shared.load(from: journal)
      // "Want to" is always there, from the first launch.
      _ = try? journal.ensureWantTo()
      // Episodes logged from a podcast's wall before they linked to Apple Podcasts.
      try? journal.linkApplePodcastsPages()
      // The network work, once per launch: this view is rebuilt at every zoom change and each
      // Mac window has its own.
      await journal.onceAtLaunch {
        // Quietly fill in page counts and fiction for books that have none (once per book).
        // Fetch covers ahead (a few at a time) so they're ready before they scroll into view.
        let covers = ((try? journal.items()) ?? []).compactMap(\.coverURL)
        Task.detached(priority: .utility) { await CoverStore.shared.prefetch(covers) }
        if lookup == nil {
          await journal.enrichBooks(using: OpenLibrarySource(), coverFallback: AppleBooksSource())
          // Podcast covers taken from Apple: the publisher's artwork from the show's feed.
          await journal.useFeedCoversForPodcasts()
          // Collections grow: new episodes, books and films, and what's known about the rest.
          await journal.refreshCollections(using: CollectionEngine())
          // Covers the lookups just found: fetch them now, not when they scroll into view.
          let found = ((try? journal.items()) ?? []).compactMap(\.coverURL)
          await CoverStore.shared.prefetch(found)
        }
      }
      LaunchCheck.finish(journal)
    }
    .sheet(isPresented: compactSheetBinding) {
      if let item = selectedItem {
        ReflectionPane(journal: journal, item: item) { selection = nil }
          .id(item.id)
          .undoToasts(toasts, journal: journal)
      }
    }
    #if os(macOS)
      .frame(minWidth: 820, minHeight: 560)
    #endif
  }

  // MARK: Header

  private func tabs(spacing: CGFloat) -> some View {
    HStack(spacing: spacing) {
      viewTab("Library", isOn: tab == .library) { tab = .library }
      viewTab("Collections", isOn: tab == .collections) { tab = .collections }
      viewTab("Voices", isOn: tab == .people) { tab = .people }
      viewTab("Stats", isOn: tab == .stats) { tab = .stats }
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: isCompact ? 14 : 18) {
        if !isCompact {  // on iPhone the tabs need the width; the greeting says enough
          Text("mull").font(Theme.sans(14, .bold))
        }
        if isCompact {
          // Longer names (German "Statistik") on a narrow iPhone: the tabs move closer together.
          ViewThatFits(in: .horizontal) {
            tabs(spacing: 18)
            tabs(spacing: 10)
          }
        } else {
          tabs(spacing: 14)
        }
        Spacer()
        if isCompact {
          HeaderMenu(journal: journal) { showsTemplates = true }
        } else {
          Button("Templates") { showsTemplates = true }
            .buttonStyle(.plain).font(Theme.sans(13)).foregroundStyle(Theme.muted)
          ExportButton(journal: journal)
        }
      }
      (Text(greeting).font(Theme.serif(isCompact ? 30 : 38))
        + Text(" ")
        + Text("What stayed with you?").font(Theme.serif(isCompact ? 30 : 38, italic: true))
        .foregroundColor(Theme.gold))
        .accessibilityAddTraits(.isHeader)
      AddItemField(
        journal: journal, lookup: lookup, didLog: { selection = $0.id }, collect: collect,
        focusesOnAppear: (try? journal.items().isEmpty) ?? false
      )
      .frame(maxWidth: 520)
      .zIndex(1)
      SavedForLaterStrip(journal: journal, selection: $navigation.selection)
    }
    .zIndex(1)
  }

  private func viewTab(_ title: LocalizedStringKey, isOn: Bool, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Text(title).font(Theme.sans(isCompact ? 15 : 13, isOn ? .semibold : .regular))
        .fixedSize()
        .foregroundStyle(isOn ? Theme.ink : Theme.muted)
        .padding(.bottom, 3)
        .overlay(alignment: .bottom) { if isOn { Theme.gold.frame(height: 1.5) } }
    }
    .buttonStyle(.plain)
  }

  private var greeting: String {
    switch DayPart(hour: Calendar.current.component(.hour, from: Date())) {
    case .morning: String(localized: "Good morning.")
    case .afternoon: String(localized: "Good afternoon.")
    case .evening: String(localized: "Good evening.")
    }
  }

  /// Mac: the window's hidden title strip (with its buttons), which takes the mouse; none in
  /// full screen. The page goes under it, so it's measured, not guessed.
  private func titleStrip(_ geometry: GeometryProxy) -> CGFloat {
    #if os(macOS)
      geometry.safeAreaInsets.top
    #else
      0
    #endif
  }

  /// The page's first row (the tabs), from the top of the scroll view.
  private func topInset(strip: CGFloat) -> CGFloat {
    #if os(macOS)
      TopBarLayout.contentTop(strip: strip)
    #else
      16
    #endif
  }

  // MARK: Layout

  private func columns(for width: CGFloat) -> Int {
    GalleryColumns.count(for: width, isCompact: isCompact)
  }

  /// Renames a person everywhere; their pane stays open under the new name.
  private func rename(_ name: String, to newName: String) {
    try? journal.renameCreator(name, to: newName)
    selectedPerson = Journal.creatorName(typed: newName)
  }

  private var paneWidth: CGFloat {
    let paneOpen: Bool
    switch tab {
    case .library: paneOpen = selectedItem != nil
    case .people: paneOpen = currentPerson != nil
    case .stats, .collections: paneOpen = false
    }
    return !paneOpen || isCompact ? 0 : Theme.paneWidth
  }

  private var currentPerson: Person? {
    guard let selectedPerson else { return nil }
    return ((try? journal.people()) ?? []).first { $0.name == selectedPerson }
  }

  /// Gathers the collection an offer names and keeps it; the Collections tab shows it filling.
  private func collect(_ offer: CollectionOffer) {
    tab = .collections
    Task { await collector.collect(offer) }
  }

  /// Shows an entry's pane in the library (from a person's page).
  private func open(_ id: UUID) {
    selectedPerson = nil
    tab = .library
    selection = id
  }

  private var selectedItem: LoggedItem? {
    guard let selection else { return nil }
    return try? journal.item(selection)
  }

  /// A click on empty space: closes the open pane and the library search (clearing it, so it
  /// can collapse back to the icon), and takes focus off any text field.
  private func closePanes() {
    selection = nil
    selectedPerson = nil
    searchText = ""
    TextFocus.clear()
  }

  private var compactTemplatesBinding: Binding<Bool> {
    Binding(
      get: { isCompact && showsTemplates },
      set: { if !$0 { showsTemplates = false } })
  }

  private var compactPersonBinding: Binding<Bool> {
    Binding(
      get: { isCompact && tab == .people && selectedPerson != nil },
      set: { if !$0 { selectedPerson = nil } })
  }

  private var compactSheetBinding: Binding<Bool> {
    Binding(
      get: { isCompact && selection != nil },
      set: { if !$0 { selection = nil } })
  }
}
