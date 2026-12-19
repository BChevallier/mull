import JournalCore
import SwiftUI

/// Where a picked hit goes: logged in the journal (each hit can also be added to collections
/// with its "Add to…" menu), or added to one collection, grey.
enum AddTarget: Equatable {
  case journal
  case collection(UUID, name: String)
}

/// "What did you just finish?": one box, no forms. Typing searches books (more sources later);
/// pick a hit, or add exactly what you typed. Logging never waits for the network. On a wall,
/// the same box adds hits to that collection instead.
struct AddItemField: View {
  let journal: Journal
  /// Fixed sources for tests; `nil` means the live sources.
  let lookup: Lookup?
  let didLog: (LoggedItem) -> Void
  /// "Collect" was chosen (its row here, or a show's sheet): the whole collection.
  var collect: (CollectionOffer) -> Void = { _ in }
  var target: AddTarget = .journal
  /// Focused as soon as it shows: a new user's Library, with nothing logged yet.
  var focusesOnAppear = false

  @State private var text = ""
  @State private var result = LookupResult.empty
  @State private var searchedText = ""
  /// The arrow keys chose a row: answers still coming in don't move the highlight.
  @State private var movedHighlight = false
  /// The highlighted row: an index into the hits, or `nil` for "Add '<text>'".
  @State private var highlighted: Int?
  @State private var errorMessage: String?
  /// A show (podcast or series) picked in search: its sheet is open.
  @State private var pickingShow: Candidate?
  /// The medium the search is narrowed to; `nil` is All. Back to All for each new search
  /// (`MediumFilter.keeps`).
  @State private var medium: MediaType?
  /// The chips on offer: All, then each medium the search sources can find.
  @State private var chipMedia: [MediaType?] = []
  /// A writer, director or series the text names closely (Wikidata), and what it was asked for.
  @State private var namedOffer: CollectionOffer?
  @State private var namedOfferKey: SearchKey?
  /// The searches still running (hits, and the Collect offer): the ring shows while either
  /// is the one for what's typed now.
  @State private var searchingKey: SearchKey?
  @State private var offeringKey: SearchKey?
  /// The last hit added to a collection: "Added to … · Undo" while the results stay open, so
  /// several can be added in a row.
  @State private var added: SlotAddition?
  /// The row under the pointer (Mac), whose "Add to…" button shows.
  @State private var hovered: Int?
  /// "New Collection…" was chosen for this hit: its name is asked, then the hit goes in.
  @State private var namingFor: Candidate?
  @FocusState private var isFocused: Bool

  private var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var hits: [Candidate] {
    searchedText == query ? Array(result.candidates.prefix(Lookup.visibleHits)) : []
  }
  private var showsResults: Bool { isFocused && !query.isEmpty }
  private var isLoading: Bool {
    let key = SearchKey(query: query, medium: medium)
    return searchingKey == key || offeringKey == key
  }
  /// The one "Collect" row: a writer, director or series named as typed, else a podcast or
  /// series among the hits. Only when logging, not on a wall.
  private var offer: CollectionOffer? {
    guard target == .journal else { return nil }
    return CollectionEngine.chosenOffer(
      named: namedOfferKey == SearchKey(query: query, medium: medium) ? namedOffer : nil,
      text: query, hits: hits, medium: medium, isLink: result.isLink)
  }

  var body: some View {
    TextField(placeholder, text: $text)
      .textFieldStyle(.plain)
      .focused($isFocused)
      .font(Theme.sans(16))
      .padding(.leading, 16)
      // Room for the loading ring, kept even when it's gone so the text never shifts.
      .padding(.trailing, 16 + Theme.loadingRing + 8)
      .frame(minHeight: 48)
      .overlay(alignment: .trailing) {
        if isLoading { LoadingRing().padding(.trailing, 16).transition(.opacity) }
      }
      .animation(.easeOut(duration: 0.2), value: isLoading)
      .background(Theme.fieldFill, in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.gold.opacity(0.25)))
      // Clicking anywhere in the box (not just on the line of text) focuses the field.
      .contentShape(RoundedRectangle(cornerRadius: 12))
      .onTapGesture { isFocused = true }
      .onAppear { if focusesOnAppear { isFocused = true } }
      .onSubmit(submit)
      // ⌥-Return: the highlighted hit goes to the last used collection instead of being logged.
      .onKeyPress(keys: [.return]) { press in
        guard target == .journal, press.modifiers.contains(.option), showsResults,
          searchedText == query,
          let highlighted, hits.indices.contains(highlighted)
        else { return .ignored }
        addToLastUsed(hits[highlighted])
        return .handled
      }
      .onKeyPress(.downArrow) { move(by: 1) }
      .onKeyPress(.upArrow) { move(by: -1) }
      .onKeyPress(.escape) {
        text = ""
        return .handled
      }
      // Tab / Shift-Tab: the next or previous medium chip while results show.
      .onKeyPress(keys: [.tab]) { press in
        guard showsResults else { return .ignored }
        cycleMedium(by: press.modifiers.contains(.shift) ? -1 : 1)
        return .handled
      }
      .onChange(of: query) { old, new in
        if !MediumFilter.keeps(from: old, to: new) { medium = nil }
        added = nil
      }
      .onAppear { chipMedia = MediumFilter.choices }
      .onChange(of: isFocused) {
        if isFocused { chipMedia = MediumFilter.choices }
      }
      .overlay(alignment: .topLeading) {
        if showsResults { results.offset(y: 54) }
      }
      .task(id: SearchKey(query: query, medium: medium)) { await search() }
      .task(id: SearchKey(query: query, medium: medium)) { await findOffer() }
      .namePrompt(
        "New Collection",
        isPresented: Binding(get: { namingFor != nil }, set: { if !$0 { namingFor = nil } }),
        confirm: "Create"
      ) { name in
        guard let hit = namingFor else { return }
        keep { try journal.addSlot(hit, to: try journal.newCollection(named: name)) }
      }
      .sheet(item: $pickingShow) { show in
        ShowSheet(
          journal: journal, show: show,
          collect: { offer in
            pickingShow = nil
            result = .empty
            choose(offer)
          }
        ) { item in
          pickingShow = nil
          run { item }
        } cancel: {
          pickingShow = nil
        }
        #if os(iOS)
          .presentationDetents([.medium, .large])
        #endif
      }
  }

  // MARK: Results

  private var mediumChips: some View { MediumChips(media: chipMedia, medium: $medium) }

  private func cycleMedium(by step: Int) {
    medium = MediumFilter.next(after: medium, in: chipMedia, step: step)
  }

  private var results: some View {
    VStack(alignment: .leading, spacing: 0) {
      if !isResolvedLink { mediumChips }
      if let added { addedRow(added) }
      if let offer {
        Button {
          choose(offer)
        } label: {
          CollectRow(offer: offer, isHighlighted: highlighted == AddFieldKeys.offerRow)
        }
        .buttonStyle(.plain)
      }
      ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
        hitRow(hit, at: index)
      }
      // A typed title has no medium: it can't fill a slot.
      if !isResolvedLink && target == .journal { addTypedTextRow }
      if result.someSourcesFailed && hits.isEmpty && searchedText == query {
        Text("Search is unavailable right now. You can still add it as typed.")
          .font(Theme.note)
          .foregroundStyle(Theme.muted)
          .padding(8)
      }
      if let errorMessage {
        Text(errorMessage).font(Theme.note).foregroundStyle(Theme.gold).padding(8)
      }
    }
    .padding(4)
    #if os(macOS)
      .frame(minWidth: 340, alignment: .leading)
    #endif
    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line))
    .shadow(color: Theme.fieldShadow, radius: 18, y: 8)
  }

  private var placeholder: LocalizedStringKey {
    switch target {
    case .journal: "What did you just finish?"
    case .collection(_, let name): "Add to \(name)…"
    }
  }

  @ViewBuilder
  private func hitRow(_ hit: Candidate, at index: Int) -> some View {
    switch target {
    case .journal:
      // Under the pointer, or a row the arrow keys moved to; not the best match picked for
      // Return, or it would never go away.
      let showsAddTo =
        Self.alwaysShowsAddTo || hovered == index || (movedHighlight && highlighted == index)
      Button {
        log(hit)
      } label: {
        HitRow(hit: hit, isHighlighted: highlighted == index, trailingRoom: 36)
      }
      .buttonStyle(.plain)
      .overlay(alignment: .trailing) {
        Menu {
          addToMenu(hit)
        } label: {
          Image(systemName: "plus")
            .font(Theme.sans(14))
            .foregroundStyle(Theme.muted)
            .frame(width: 36, height: 44)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .opacity(showsAddTo ? 1 : 0)
        .help("Add to… (⌥↩ adds to the last used)")
        .accessibilityLabel(Text("Add to…"))
      }
      .onHover { inside in
        if inside { hovered = index } else if hovered == index { hovered = nil }
      }
      .contextMenu { addToMenu(hit) }
    case .collection(let id, _):
      Button {
        add(hit, to: id)
      } label: {
        HitRow(hit: hit, isHighlighted: highlighted == index)
      }
      .buttonStyle(.plain)
    }
  }

  private func addToMenu(_ hit: Candidate) -> some View {
    AddToMenuItems(
      journal: journal, subject: .hit(hit),
      done: {
        added = $0
        errorMessage = nil
      },
      failed: { errorMessage = String(localized: "That couldn't be saved. Please try again.") },
      newCollection: { namingFor = hit })
  }

  /// iPhone has no pointer to hover with: the button is always there.
  private static var alwaysShowsAddTo: Bool {
    #if os(iOS)
      true
    #else
      false
    #endif
  }

  /// "Added to Want to · Undo", "Removed from Want to · Undo", or "Already in Want to".
  private func addedRow(_ addition: SlotAddition) -> some View {
    HStack(spacing: 10) {
      Image(systemName: "checkmark").frame(width: 32).foregroundStyle(Theme.gold)
      addition.summary.lineLimit(1)
      Spacer(minLength: 0)
      if addition.outcome != .alreadyThere {
        Button("Undo") { undo(addition) }
          .buttonStyle(.plain).font(Theme.sans(13, .semibold)).foregroundStyle(Theme.gold)
      }
    }
    .font(Theme.note)
    .padding(8)
  }

  /// A link that resolved to an item: adding the raw URL as a title would make no sense.
  private var isResolvedLink: Bool { result.isLink && !hits.isEmpty }

  private var addTypedTextRow: some View {
    Button(action: logTypedText) {
      HStack(spacing: 10) {
        Image(systemName: "plus").frame(width: 32)
        Text("Add “\(query)”").lineLimit(1)
        Spacer(minLength: 0)
      }
      .padding(8)
      .background(highlighted == nil ? Theme.raised : .clear)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  // MARK: Actions

  private func search() async {
    guard query.count >= Lookup.minimumQueryLength else {
      result = .empty
      highlighted = nil
      searchingKey = nil
      return
    }
    let key = SearchKey(query: query, medium: medium)
    searchingKey = key
    // Wait for a pause in typing before asking the network.
    try? await Task.sleep(for: .milliseconds(300))
    guard !Task.isCancelled else { return }
    let searching = query
    let lookup = self.lookup ?? Lookup.live
    let narrowed = medium
    // Hits show as each source answers: a slow one (Open Library) never holds back the rest.
    movedHighlight = false
    for await found in lookup.searchAsItArrives(searching, medium: narrowed) {
      guard !Task.isCancelled, searching == query, narrowed == medium else { return }
      result = found
      searchedText = searching
      // A pasted link resolves to exactly one item, so Return logs it. Once the arrow keys
      // moved the highlight, later answers leave it where it was put.
      if !movedHighlight {
        highlighted =
          found.isLink
          ? hits.indices.first : Lookup.defaultPick(query: searching, candidates: hits)
      }
    }
    if searchingKey == key { searchingKey = nil }
  }

  /// Asks Wikidata once typing pauses. Not with a fixed lookup (tests and renders).
  private func findOffer() async {
    let key = SearchKey(query: query, medium: medium)
    guard lookup == nil, target == .journal, query.count >= Lookup.minimumQueryLength else {
      offeringKey = nil
      return
    }
    offeringKey = key
    try? await Task.sleep(for: .milliseconds(600))
    guard !Task.isCancelled else { return }
    let found = await CollectionEngine().namedOffer(for: query, medium: medium)
    guard !Task.isCancelled, key == SearchKey(query: query, medium: medium) else { return }
    namedOffer = found
    namedOfferKey = key
    offeringKey = nil
  }

  private func move(by step: Int) -> KeyPress.Result {
    guard showsResults else { return .ignored }
    highlighted = AddFieldKeys.highlight(
      after: highlighted, by: step, hasOffer: offer != nil, hitCount: hits.count)
    movedHighlight = true
    return .handled
  }

  private func submit() {
    let action = AddFieldKeys.returnAction(
      highlighted: highlighted, hasOffer: offer != nil, hitCount: hits.count,
      answered: searchedText == query, inCollection: target != .journal)
    switch (action, target) {
    case (.nothing, _): return
    case (.collect, _): if let offer { choose(offer) }
    case (.pick(let index), .collection(let id, _)): add(hits[index], to: id)
    case (.pick(let index), .journal): log(hits[index])
    case (.addTyped, _): logTypedText()
    }
  }

  private func log(_ hit: Candidate) {
    // A show opens its sheet: collect it, or log one episode.
    if hit.isShow {
      pickingShow = hit
      return
    }
    run { try journal.logItem(hit) }
  }

  /// Adds the hit to the last used collection ("Want to" until another was used); nothing is
  /// logged. The results stay for the next.
  private func addToLastUsed(_ hit: Candidate) {
    keep { try journal.addSlot(hit, to: try journal.lastUsedCollection()) }
  }

  /// Adds the hit to the wall's collection, grey. The results stay for the next.
  private func add(_ hit: Candidate, to collection: UUID) {
    keep { try journal.addSlot(hit, to: collection) }
  }

  private func keep(_ action: () throws -> SlotAddition) {
    do {
      added = try action()
      errorMessage = nil
    } catch {
      errorMessage = String(localized: "That couldn't be saved. Please try again.")
    }
  }

  private func undo(_ addition: SlotAddition) {
    do {
      try journal.undo(addition)
      added = nil
    } catch {
      errorMessage = String(localized: "That couldn't be saved. Please try again.")
    }
  }

  private func choose(_ offer: CollectionOffer) {
    text = ""
    namedOffer = nil
    highlighted = nil
    collect(offer)
  }

  private func logTypedText() {
    run { try journal.logItem(title: text) }
  }

  private func run(_ action: () throws -> LoggedItem) {
    do {
      let item = try action()
      text = ""
      result = .empty
      highlighted = nil
      errorMessage = nil
      didLog(item)
    } catch JournalError.emptyTitle {
      errorMessage = nil
    } catch {
      errorMessage = String(localized: "That couldn't be saved. Please try again.")
    }
  }
}

/// A search hit: cover thumbnail (or the media colour), title, creator and year.
struct HitRow: View {
  let hit: Candidate
  let isHighlighted: Bool
  /// Kept free on the right for a button laid over the row.
  var trailingRoom: CGFloat = 0

  var body: some View {
    HStack(spacing: 10) {
      CoverImage(url: hit.coverURL, mediaType: hit.mediaType)
        .frame(width: 32, height: 46)
        .clipShape(RoundedRectangle(cornerRadius: 3))
      VStack(alignment: .leading, spacing: 2) {
        Text(hit.title).font(Theme.rowTitle).lineLimit(1)
        Text(detail).font(Theme.note).foregroundStyle(Theme.muted).lineLimit(1)
      }
      Spacer(minLength: 0)
      Circle().fill(Theme.colour(for: hit.mediaType)).frame(width: 8, height: 8)
    }
    .padding(8)
    .padding(.trailing, trailingRoom)
    .background(isHighlighted ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: 6))
    .contentShape(Rectangle())
  }

  private var detail: String {
    let parts: [String?]
    if hit.isPodcastShow {
      parts = [
        Theme.name(for: hit.mediaType), hit.byline,
        hit.episodeCount.map { String(localized: "\($0) episodes") },
      ]
    } else {
      parts = [
        Theme.name(for: hit.mediaType), hit.byline,
        hit.year.map(String.init),
      ]
    }
    return parts.compactMap { $0 }.joined(separator: " · ")
  }
}

/// A cover from the web, or the media colour while loading and when there is none.
struct CoverImage: View {
  let url: URL?
  let mediaType: MediaType?

  var body: some View {
    CachedCover(url: url) { image in
      image.resizable().scaledToFill()
    } placeholder: {
      Theme.colour(for: mediaType)
    }
  }
}

/// What a search depends on: the text and the medium it's narrowed to.
private struct SearchKey: Equatable {
  let query: String
  let medium: MediaType?
}

/// "All · Books · Films · Series · Podcasts": narrows the search to one medium. Scrolls
/// sideways when the names don't fit (a narrow iPhone, German).
struct MediumChips: View {
  let media: [MediaType?]
  @Binding var medium: MediaType?

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 6) {
        ForEach(media, id: \.self) { value in
          let isOn = medium == value
          Button {
            medium = value
          } label: {
            Text(value.map { Theme.pluralName(for: $0) } ?? String(localized: "All"))
              .font(Theme.sans(12, isOn ? .semibold : .regular))
              .fixedSize()
              .padding(.horizontal, 10).padding(.vertical, 4)
              .foregroundStyle(isOn ? Theme.background : Theme.muted)
              .background(isOn ? Theme.ink : .clear, in: Capsule())
              .overlay(Capsule().strokeBorder(isOn ? .clear : Theme.line))
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(isOn ? .isSelected : [])
        }
      }
      .padding(.horizontal, 4).padding(.vertical, 4)
    }
  }
}
