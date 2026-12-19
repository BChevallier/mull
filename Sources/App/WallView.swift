import JournalCore
import SwiftUI

/// A collection opened full screen: a grid of cards (cover, title, stars), or a sortable list of
/// rows, grey until something logged matches, with how far along it is on top. Tapping one opens its panel beside the wall
/// (a sheet on iPhone): a grey slot's details and "Finished", a lit slot's reflection. The wall
/// stays where it is. Its place (chosen slot, scroll) lives in the window's `Navigation`, so a
/// zoom change, which rebuilds the window, keeps it.
struct WallView: View {
  let journal: Journal
  let collectionID: UUID
  /// Fixed search sources for tests; `nil` means the live ones.
  var lookup: Lookup?
  @Bindable var place: WallPlace
  let close: () -> Void

  /// Slots just logged, briefly larger as they light up.
  @State private var lighting: Set<UUID> = []
  /// The open slot's gold frame and stars, kept as they were until its pane closes.
  @State private var held = HeldMarks()
  /// The slot that was at the top when this wall was built (after a zoom change), to scroll
  /// back to; until then the scroll doesn't overwrite `place.top` with the first slot.
  @State private var restoring: UUID?
  /// The collection's cover is being chosen.
  @State private var choosingCover = false
  /// The collection's own review is open (Mac: in the pane's place; iPhone: a sheet).
  @State private var reviewing = false
  @State private var editingQuestions = false
  /// A whole show's slot in a list asked for its sheet, to log one of its episodes.
  @State private var pickingShow: Candidate?
  /// The last title taken out: "Removed from … · Undo" at the bottom for a few seconds.
  @State private var removed: SlotAddition?
  /// The wall has keyboard focus (a slot was chosen): Delete takes the chosen slot out.
  @FocusState private var isWallFocused: Bool
  @Environment(\.horizontalSizeClass) private var sizeClass

  init(
    journal: Journal, collectionID: UUID, lookup: Lookup? = nil, place: WallPlace,
    close: @escaping () -> Void
  ) {
    self.journal = journal
    self.collectionID = collectionID
    self.lookup = lookup
    _place = Bindable(place)
    self.close = close
    _restoring = State(initialValue: place.top)
  }

  private var isCompact: Bool { sizeClass == .compact }
  private var selected: UUID? {
    get { place.selected }
    nonmutating set { place.selected = newValue }
  }

  var body: some View {
    if let wall = try? journal.collection(collectionID) {
      let slot = wall.slots.first { $0.id == selected }
      HStack(spacing: 0) {
        grid(wall)
          // A click on empty space closes the add field's results.
          .contentShape(Rectangle())
          .onTapGesture { TextFocus.clear() }
        if !isCompact, let slot {
          panel(slot, of: wall)
            .frame(width: Theme.paneWidth)
            .transition(.move(edge: .trailing))
        } else if !isCompact, reviewing {
          CollectionReviewPane(journal: journal, wall: wall) { reviewing = false }
            .paneChrome()
            .frame(width: Theme.paneWidth)
            .transition(.move(edge: .trailing))
        }
      }
      .animation(.easeOut(duration: 0.2), value: selected)
      .animation(.easeOut(duration: 0.2), value: reviewing)
      .sheet(item: $pickingShow) { show in
        ShowSheet(journal: journal, show: show) { _ in
          pickingShow = nil
        } cancel: {
          pickingShow = nil
        }
        #if os(iOS)
          .presentationDetents([.medium, .large])
        #endif
      }
      .onChange(of: selected, initial: true) { _, open in
        holdMarks(keeping: open)
        if open != nil { reviewing = false }
      }
      .onChange(of: wall.canReview) { _, can in if !can { reviewing = false } }
      .background(Theme.background.ignoresSafeArea())
      .foregroundStyle(Theme.ink)
      .sheet(
        isPresented: Binding(
          get: { isCompact && selected != nil }, set: { if !$0 { selected = nil } })
      ) {
        if let slot { panel(slot, of: wall) }
      }
      .sheet(isPresented: Binding(get: { isCompact && reviewing }, set: { reviewing = $0 })) {
        CollectionReviewPane(journal: journal, wall: wall) { reviewing = false }
          .background(Theme.surface)
          .presentationDetents([.large])
      }
    }
  }

  private func grid(_ wall: CollectionOverview) -> some View {
    VStack(alignment: .leading, spacing: 18) {
      Button(action: close) {
        Label("Collections", systemImage: "chevron.left").font(Theme.sans(14, .semibold))
      }
      .buttonStyle(.plain).foregroundStyle(Theme.muted)
      // Esc closes an open panel first (its own close button), the wall after.
      .keyboardShortcut(selected == nil ? .cancelAction : nil)
      header(wall)
      // iPhone: the grid or list switch under the header, for lack of width.
      if isCompact { WallControls(journal: journal, wall: wall) }
      // Something the collection lacks: search for it and it goes in, grey.
      AddItemField(
        journal: journal, lookup: lookup, didLog: { _ in },
        target: .collection(wall.id, name: wall.name)
      )
      .frame(maxWidth: 520)
      .zIndex(1)
      GeometryReader { geometry in
        let side = Theme.wallCardSide(in: geometry.size.width, isCompact: isCompact)
        ScrollViewReader { scroller in
          ScrollView {
            Group {
              if wall.layout == .list {
                LazyVStack(spacing: 0) {
                  ForEach(wall.sortedSlots) { slot in
                    SlotRow(
                      slot: slot, colour: wall.colour(of: slot), isCompact: isCompact,
                      isSelected: selected == slot.id
                    )
                    .id(slot.id)
                    .onTapGesture { toggle(slot) }
                    .accessibilityAction { toggle(slot) }
                    .modifier(actions(slot, of: wall, alignment: .trailing))
                  }
                }
                .scrollTargetLayout()
              } else {
                // As many fixed columns as fit, from the left edge: adaptive columns of a fixed
                // size would be centred, shifting the cards right of the header and field.
                let columns = Theme.wallColumns(in: geometry.size.width, side: side)
                LazyVGrid(
                  columns: Array(
                    repeating: GridItem(
                      .fixed(side), spacing: Theme.wallCardSpacing, alignment: .top),
                    count: columns),
                  spacing: Theme.wallCardSpacing
                ) {
                  ForEach(wall.slots) { slot in
                    SlotCard(
                      slot: slot, marks: held.marks(of: slot.id, now: SlotMarks(slot)),
                      colour: wall.colour(of: slot), side: side,
                      isSelected: selected == slot.id, isLighting: lighting.contains(slot.id)
                    )
                    .id(slot.id)
                    .onTapGesture { toggle(slot) }
                    .accessibilityAction { toggle(slot) }
                    .modifier(actions(slot, of: wall, alignment: .topTrailing))
                  }
                }
                .frame(
                  width: CGFloat(columns) * side + CGFloat(columns - 1) * Theme.wallCardSpacing
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .scrollTargetLayout()
              }
            }
            .padding(.vertical, 4)
          }
          // Delete (or forward delete) takes the chosen slot out; its pane closes.
          .focusable()
          .focused($isWallFocused)
          .focusEffectDisabled()
          .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            guard let slot = wall.slots.first(where: { $0.id == selected }) else {
              return .ignored
            }
            remove(slot)
            return .handled
          }
          // Remembers the first card in view, so the wall comes back there after a zoom change
          // (not while it is still going back there).
          .onScrollTargetVisibilityChange(idType: UUID.self, threshold: 0.5) { visible in
            // A reflow (the panel opening) can report no cards for a moment: keep the last.
            if restoring == nil, let top = visible.first { place.top = top }
          }
          // Once the grid has its width (it starts at zero, one card per row), go back there.
          .task(id: geometry.size.width) {
            guard geometry.size.width > 0, let slot = restoring else { return }
            await Task.yield()
            scroller.scrollTo(slot, anchor: .top)
            restoring = nil
          }
          // The panel narrows the wall and the grid reflows: keep the chosen slot in view.
          .onChange(of: selected) { _, slot in
            if let slot { withAnimation { scroller.scrollTo(slot, anchor: .center) } }
          }
        }
      }
    }
    .padding(.horizontal, isCompact ? 18 : 40)
    .padding(.vertical, 24)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .overlay(alignment: .bottom) {
      if let removed {
        UndoToast(addition: removed) { undo(removed) }
          .padding(.bottom, 24)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .animation(.easeOut(duration: 0.2), value: removed)
    // It goes by itself after a while; another removal starts the wait again.
    .task(id: removed) {
      guard removed != nil else { return }
      try? await Task.sleep(for: .seconds(6))
      if !Task.isCancelled { removed = nil }
    }
  }

  /// × on hover, swipe, the context menu, and dragging where the collection is put in order by
  /// hand (in the list, only while it shows that order).
  private func actions(
    _ slot: CollectionOverview.Slot, of wall: CollectionOverview, alignment: Alignment
  ) -> SlotActions {
    SlotActions(
      slotID: slot.id, removeAlignment: alignment,
      canReorder: wall.canReorder && (wall.layout == .grid || wall.sort == .collection),
      remove: { remove(slot) },
      moveHere: { moved in withAnimation { try? journal.moveSlot(moved, onto: slot.id) } })
  }

  /// The collection's cover, large, beside its name and how far along it is. Mac: the grid or
  /// list switch beside the progress bar.
  private func header(_ wall: CollectionOverview) -> some View {
    HStack(alignment: .center, spacing: isCompact ? 16 : 24) {
      CollectionCover(
        url: wall.coverURL, fraction: wall.progress.fraction, colour: colour(of: wall),
        size: Theme.collectionCover(isCompact: isCompact), isReviewed: wall.isReviewed
      )
      .contentShape(Rectangle())
      .onTapGesture { choosingCover = true }
      .contextMenu { Button("Change Cover…") { choosingCover = true } }
      .accessibilityAddTraits(.isButton)
      .accessibilityLabel(Text("Change Cover…"))
      .sheet(isPresented: $choosingCover) {
        CoverPicker(journal: journal, target: .collection(wall.id)) { choosingCover = false }
          .coverPickerSize()
      }
      VStack(alignment: .leading, spacing: isCompact ? 10 : 14) {
        Text(wall.name).font(Theme.serif(isCompact ? 28 : 34))
          .lineLimit(3).minimumScaleFactor(0.7)
        if isCompact {
          WallProgress(progress: wall.progress, colour: colour(of: wall))
        } else {
          HStack(alignment: .progressBar, spacing: 32) {
            WallProgress(progress: wall.progress, colour: colour(of: wall))
            WallControls(journal: journal, wall: wall)
              .alignmentGuide(.progressBar) { $0[VerticalAlignment.center] }
          }
        }
        // The cover's credit, quiet under the progress: Apple's store page, a Commons portrait.
        if let credit = wall.coverCredit {
          CoverCreditLink(credit: credit)
        }
        if wall.canHaveQuestions {
          Button {
            editingQuestions = true
          } label: {
            Label {
              wall.questions.isEmpty
                ? Text("Add questions…") : Text("\(wall.questions.count) own questions")
            } icon: {
              Image(systemName: "questionmark.bubble")
            }
          }
          .buttonStyle(.plain).font(Theme.sans(13)).foregroundStyle(Theme.muted)
          .sheet(isPresented: $editingQuestions) {
            CollectionQuestionsSheet(journal: journal, wall: wall) { editingQuestions = false }
          }
        }
        // Only once every slot is logged; a collection that grew waits until it's finished again.
        if wall.canReview {
          Button {
            selected = nil
            reviewing = true
          } label: {
            Label {
              wall.isReviewed ? Text("Your review") : Text("Review this collection")
            } icon: {
              Image(systemName: wall.isReviewed ? "star.fill" : "star")
            }
          }
          .buttonStyle(.plain).font(Theme.sans(14, .semibold)).foregroundStyle(Theme.gold)
        }
      }
    }
  }

  /// A lit slot's entry to reflect on, or a grey slot's details to finish it.
  @ViewBuilder
  private func panel(_ slot: CollectionOverview.Slot, of wall: CollectionOverview) -> some View {
    if let entry = slot.entryID, let item = try? journal.item(entry) {
      ReflectionPane(
        journal: journal, item: item, collectionID: wall.id, removeFromCollection: { remove(slot) }
      ) { selected = nil }
      .id(item.id)
    } else {
      SlotPane(
        slot: slot, colour: wall.colour(of: slot), finish: { finish(slot) },
        chooseEpisode: slot.show.map { show in { pickingShow = show } }, remove: { remove(slot) }
      ) {
        selected = nil
      }
      .id(slot.id)
    }
  }

  /// Takes a title off the wall (a refresh doesn't bring it back); its entry, if logged, stays
  /// in the journal. Undo puts it back where it was.
  private func remove(_ slot: CollectionOverview.Slot) {
    if selected == slot.id { selected = nil }
    withAnimation { removed = try? journal.removeSlot(slot.id) }
  }

  private func undo(_ removal: SlotAddition) {
    withAnimation {
      try? journal.undo(removal)
      removed = nil
    }
  }

  /// Opens the slot's panel, or closes it if it is already open.
  private func toggle(_ slot: CollectionOverview.Slot) {
    TextFocus.clear()
    isWallFocused = true
    selected = selected == slot.id ? nil : slot.id
  }

  private func colour(of wall: CollectionOverview) -> Color { wall.colour }

  /// Holds the open slot's marks as they are, and shows those of slots no longer open: after
  /// the pane has slid away, with the same small pop as lighting up, for those that changed.
  private func holdMarks(keeping open: UUID?) {
    func now() -> [UUID: SlotMarks] {
      let slots = (try? journal.collection(collectionID))?.slots ?? []
      return Dictionary(uniqueKeysWithValues: slots.map { ($0.id, SlotMarks($0)) })
    }
    if let open, let marks = now()[open] { held.hold(open, marks) }
    Task {
      try? await Task.sleep(for: .milliseconds(250))
      let changed = held.release(keeping: selected, now: now())
      guard !changed.isEmpty else { return }
      withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { lighting.formUnion(changed) }
      try? await Task.sleep(for: .milliseconds(350))
      withAnimation(.easeOut(duration: 0.25)) { lighting.subtract(changed) }
    }
  }

  /// Logs the slot; it lights up and its panel becomes its entry's reflection.
  private func finish(_ slot: CollectionOverview.Slot) {
    guard !slot.isLit, (try? journal.logSlot(slot.id)) != nil else { return }
    withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { _ = lighting.insert(slot.id) }
    Task {
      try? await Task.sleep(for: .milliseconds(350))
      withAnimation(.easeOut(duration: 0.25)) { _ = lighting.remove(slot.id) }
    }
  }
}

extension VerticalAlignment {
  /// The middle of a wall's progress bar: the Mac's grid or list switch lines up with it.
  private enum ProgressBar: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> CGFloat {
      context[VerticalAlignment.center]
    }
  }
  static let progressBar = VerticalAlignment(ProgressBar.self)
}

/// Items done, and hours where lengths are known, as a bar and a line of text.
struct WallProgress: View {
  let progress: CollectionOverview.Progress
  let colour: Color

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      GeometryReader { geometry in
        ZStack(alignment: .leading) {
          Capsule().fill(Theme.unlitSlot)
          Capsule().fill(colour).frame(width: geometry.size.width * progress.fraction)
        }
      }
      .frame(height: 6)
      .alignmentGuide(.progressBar) { $0[VerticalAlignment.center] }
      Text(summary).font(Theme.sans(13)).foregroundStyle(Theme.muted).monospacedDigit()
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(summary))
  }

  private var summary: String {
    let items = String(localized: "\(progress.lit) of \(progress.of)")
    guard progress.ofMinutes > 0 else { return items }
    let hours = String(
      localized:
        "\(Theme.duration(progress.litMinutes)) of \(Theme.duration(progress.ofMinutes))")
    return "\(items) · \(hours)"
  }
}

/// A slot as a card on its wall: its cover square, with everything written on it (number or
/// place, stars, title). VoiceOver reads it as one button: its number or place and title, then
/// whether it is logged and its rating.
struct SlotCard: View {
  let slot: CollectionOverview.Slot
  /// Its gold frame and stars as shown (held while its pane is open).
  var marks: SlotMarks? = nil
  let colour: Color
  let side: CGFloat
  let isSelected: Bool
  let isLighting: Bool

  var body: some View {
    SlotSquare(
      slot: slot, marks: shown, colour: colour, size: side, isSelected: isSelected,
      isLighting: isLighting
    )
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      Text(slot.badge.map { "\($0.spoken(for: slot.mediaType)), \(slot.title)" } ?? slot.title)
    )
    .accessibilityValue(Text(accessibilityValue))
    .accessibilityAddTraits(.isButton)
  }

  private var shown: SlotMarks { marks ?? SlotMarks(slot) }

  /// "logged, with a takeaway, Rated 4 out of 5".
  private var accessibilityValue: String {
    let state =
      switch (slot.isLit, shown.hasTakeaway) {
      case (false, _): String(localized: "not logged")
      case (true, true): String(localized: "logged, with a takeaway")
      case (true, false): String(localized: "logged")
      }
    guard let rating = shown.rating else { return state }
    return "\(state), \(String(localized: "Rated \(rating) out of 5"))"
  }
}

/// One slot: its cover in black and white and dimmed until logged, in colour once logged, with
/// a thin gold frame once its entry has a takeaway. Without a cover, a plain square in the
/// collection's colour. Written on it: a podcast episode's number or a TV episode's place, small
/// at the top left; the title on one line at the bottom left, the stars just above it once
/// rated. Shades behind the writing keep it readable on any cover. A dot marks it saved for later.
struct SlotSquare: View {
  let slot: CollectionOverview.Slot
  let marks: SlotMarks
  let colour: Color
  let size: CGFloat
  let isSelected: Bool
  let isLighting: Bool
  /// "Differentiate without colour": logged slots also carry a check, not only their colour.
  @Environment(\.marksLitWithoutColour) private var withoutColour

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Theme.size(4))
    ZStack {
      // Without a cover: the collection's colour once logged, grey before.
      shape.fill(slot.isLit ? colour : Theme.unlitSlot)
      // Held to the square: a portrait cover filling it would otherwise make the stack taller
      // and push the writing below the visible part.
      SlotCover(url: slot.coverURL, isLit: slot.isLit).frame(width: size, height: size).clipped()
      if slot.badge != nil {
        LinearGradient(
          colors: [Theme.slotBadgeShade, .clear], startPoint: .top,
          endPoint: UnitPoint(x: 0.5, y: 0.35))
      }
      LinearGradient(
        colors: [.clear, Theme.slotTitleShade], startPoint: UnitPoint(x: 0.5, y: 0.45),
        endPoint: .bottom)
      writing
    }
    .frame(width: size, height: size)
    .clipShape(shape)
    .overlay {
      if marks.hasTakeaway { shape.strokeBorder(Theme.gold, lineWidth: Theme.size(2)) }
    }
    .overlay {
      shape.strokeBorder(Theme.ink.opacity(isSelected ? 0.9 : 0), lineWidth: Theme.size(2))
        .padding(marks.hasTakeaway ? -Theme.size(3) : 0)
    }
    .overlay(alignment: .bottomTrailing) {
      if withoutColour && slot.isLit { LitCheck(size: Theme.size(14)) }
    }
    .overlay(alignment: .topTrailing) {
      if slot.isSavedForLater {
        Circle().fill(Theme.ink).frame(width: Theme.size(7), height: Theme.size(7))
          .padding(Theme.size(5))
      }
    }
    .scaleEffect(isLighting ? 1.25 : 1)
    .brightness(isLighting ? 0.25 : 0)
    .zIndex(isLighting ? 1 : 0)
    .contentShape(Rectangle())
  }

  /// The number or place at the top left; the stars and the title at the bottom left.
  private var writing: some View {
    VStack(alignment: .leading, spacing: Theme.size(2)) {
      if let badge = slot.badge {
        Text(verbatim: badge.text)
          .font(Theme.slotBadge(side: size)).lineLimit(1).minimumScaleFactor(0.6)
          .foregroundStyle(Theme.slotBadgeInk)
      }
      Spacer(minLength: 0)
      RatingStars(rating: marks.rating, font: Theme.slotStars(side: size), onCover: true)
      Text(verbatim: slot.title)
        .font(Theme.slotTitle(side: size)).lineLimit(1).truncationMode(.tail)
        .foregroundStyle(Theme.slotTitleInk(isLit: slot.isLit))
    }
    .shadow(color: Theme.shadow, radius: 2)
    .padding(Theme.slotInset)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }
}

/// A slot's cover, whole and centred in its square: in colour once logged; before, its
/// black-and-white copy, darkened. Nothing until it has loaded (the square's own fill shows
/// meanwhile, and around a cover that isn't square).
struct SlotCover: View {
  let url: URL?
  let isLit: Bool

  var body: some View {
    StoredCover(url: url, isGrey: !isLit, refresh: .onEveryChange) { image in
      ZStack {
        if let image {
          // The whole cover, centred in its square: never cropped.
          Image(decorative: image, scale: 1).resizable().scaledToFit()
            .overlay { if !isLit { Color.black.opacity(Theme.unlitSlotDimming) } }
        }
      }
    }
  }
}

extension SlotBadge {
  /// "#212", "S2 E6".
  var text: String {
    switch self {
    case .number(let number): String(localized: "#\(number)")
    case .episode(let place): String(localized: "S\(place.season) E\(place.episode)")
    }
  }

  /// For VoiceOver: "Episode 212" (a podcast), "Number 2" (a book or film in its series),
  /// "Season 2, episode 6".
  func spoken(for mediaType: MediaType?) -> String {
    switch self {
    case .number(let number) where mediaType == .podcastEpisode:
      String(localized: "Episode \(number)")
    case .number(let number): String(localized: "Number \(number)")
    case .episode(let place):
      String(localized: "Season \(place.season), episode \(place.episode)")
    }
  }
}

/// A grey slot's panel: what it is (cover, title, year, length, its page) and "Finished"; for
/// a whole show in a list, "Choose an episode…" instead.
struct SlotPane: View {
  let slot: CollectionOverview.Slot
  let colour: Color
  let finish: () -> Void
  /// Opens a whole show's sheet; `nil` for anything logged in one tap.
  var chooseEpisode: (() -> Void)?
  /// Takes it off the wall for good.
  var remove: (() -> Void)?
  let close: () -> Void
  @Environment(\.horizontalSizeClass) private var sizeClass

  private var isCompact: Bool { sizeClass == .compact }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .top, spacing: 16) {
        ZStack {
          RoundedRectangle(cornerRadius: Theme.size(6)).fill(colour)
          SlotCover(url: slot.coverURL, isLit: true)
        }
        .frame(width: Theme.size(96), height: Theme.size(96))
        .clipShape(RoundedRectangle(cornerRadius: Theme.size(6)))
        VStack(alignment: .leading, spacing: 4) {
          if let badge = slot.badge {
            Text(verbatim: badge.text).font(Theme.sans(13, .semibold)).foregroundStyle(colour)
          }
          Text(slot.title).font(Theme.sans(24, .bold)).fixedSize(horizontal: false, vertical: true)
          if let detail {
            Text(detail).font(Theme.sans(13)).foregroundStyle(Theme.muted)
          }
        }
        Spacer(minLength: 8)
        CloseButton(action: close)
      }
      if let link = slot.link {
        Link(destination: link) {
          Label("Open its page", systemImage: "arrow.up.right").font(Theme.sans(13))
        }
        .foregroundStyle(Theme.muted)
      }
      if let credit = slot.coverCredit {
        CoverCreditLink(credit: credit)
      }
      Button(action: chooseEpisode ?? finish) {
        Text(chooseEpisode == nil ? "Finished" : "Choose an episode…").font(
          Theme.sans(15, .semibold)
        )
        .frame(maxWidth: .infinity).padding(.vertical, Theme.size(10))
        .background(colour, in: Capsule()).foregroundStyle(Theme.onGold)
      }
      .buttonStyle(.plain)
      .keyboardShortcut(.defaultAction)
      if let remove {
        RemoveFromCollectionButton(remove: remove)
      }
      Spacer()
    }
    .padding(.horizontal, isCompact ? 22 : 34).padding(.vertical, isCompact ? 28 : 38)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .paneChrome()
    .foregroundStyle(Theme.ink)
  }

  private var detail: String? {
    let parts = [slot.year.map(String.init), slot.durationMinutes.map(Theme.duration)]
      .compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }
}

extension EnvironmentValues {
  /// "Differentiate without colour" is on: logged slots carry a check too. Set at the window's
  /// root from the system setting (read-only there, so renders set this instead).
  @Entry var marksLitWithoutColour = false
}

/// Logged, said without colour: a small check on the slot, shown with "Differentiate without
/// colour" (the lit and grey slots otherwise differ only by colour).
struct LitCheck: View {
  let size: CGFloat

  var body: some View {
    Image(systemName: "checkmark.circle.fill")
      .font(.system(size: size, weight: .semibold))
      .symbolRenderingMode(.palette)
      .foregroundStyle(Theme.background, Theme.ink)
      .padding(Theme.size(4))
      .accessibilityHidden(true)
  }
}
