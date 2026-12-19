import JournalCore
import SwiftUI

/// The reflection pane: rating, tags, takeaways and questions for one entry. Every change is
/// saved as it happens.
struct ReflectionPane: View {
  let journal: Journal
  let item: LoggedItem
  /// The wall it was opened from: its slots' covers are offered when choosing this one's.
  var collectionID: UUID?
  /// Opened from a wall: takes its slot off the wall (the entry stays).
  var removeFromCollection: (() -> Void)?
  let close: () -> Void
  @State private var choosingCover = false
  @State private var reflection = Reflection(fields: [])
  @State private var loaded = false
  /// What's in the journal right now; a change is saved only when it differs, so opening the
  /// pane never counts as an edit (saving also takes an item out of Saved for later).
  @State private var lastSaved: Reflection?
  @State private var errorMessage: String?
  /// Goes up when a save gives the entry its first written answer; it triggers the haptic.
  @State private var firstWritten = 0
  /// "New Collection…" was chosen: its name is asked, then the entry goes in.
  @State private var namingCollection = false
  @Environment(UndoToasts.self) private var toasts: UndoToasts?
  @Environment(\.horizontalSizeClass) private var sizeClass

  private var isCompact: Bool { sizeClass == .compact }
  /// Side padding: the iPhone sheet needs its width for the text.
  private var inset: CGFloat { isCompact ? 22 : 36 }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          header
          if let credit = item.coverCredit {
            CoverCreditLink(credit: credit)
          }
          // Not twice: a credit linking to the same page ("View on YouTube") says it already.
          if item.showsLink, let link = item.link, let site = item.linkSite,
            item.coverCredit?.url != link
          {
            EntryLink(url: link, site: site)
          }
          LengthLine(journal: journal, item: item)
          if item.needsEpisode {
            EpisodeFields(journal: journal, item: item)
          }
          ProgressSwitch(journal: journal, item: item)
          if item.isInProgress {
            SessionsSection(journal: journal, itemID: item.id)
          }
          RatingPicker(rating: $reflection.rating)
          TagEditor(journal: journal, tags: $reflection.tags)
          fieldGroup("Takeaways", kind: .takeaway)
          fieldGroup("How does this connect to something you already know?", kind: .connection)
          fieldGroup("Review", kind: .review)
          fieldGroup("Your questions", kind: .custom)
          editActions
          if let removeFromCollection {
            RemoveFromCollectionButton(remove: removeFromCollection)
          }
          if let errorMessage {
            Text(errorMessage).font(Theme.sans(13)).foregroundStyle(Theme.gold)
          }
        }
        .padding(.horizontal, inset)
        .padding(.top, isCompact ? 28 : 40)
        .padding(.bottom, 20)
      }
      footer
    }
    .paneChrome()
    .foregroundStyle(Theme.ink)
    .task {
      reflection = (try? journal.savedReflection(for: item.id)) ?? reflection
      lastSaved = reflection
      loaded = true
    }
    // Saved elsewhere meanwhile (the Safari extension, re-read when the app comes forward):
    // shown here, so the next edit doesn't write the old copy back.
    .onChange(of: journal.storeVersion) {
      guard let stored = try? journal.savedReflection(for: item.id),
        let fresh = Reflection.reloaded(shown: reflection, lastSaved: lastSaved, stored: stored)
      else { return }
      lastSaved = fresh
      reflection = fresh
    }
    // Every change is saved straight away: no Save button, no drafts.
    .onChange(of: reflection) {
      guard loaded, reflection != lastSaved else { return }
      reportingErrors {
        if try journal.saveReflection(reflection, for: item.id) { firstWritten += 1 }
        lastSaved = reflection
      }
    }
    #if os(iOS)
      // A soft tap the first time something is written about this entry.
      .sensoryFeedback(.impact(flexibility: .soft), trigger: firstWritten)
    #endif
  }

  // MARK: Parts

  private var typeMenu: some View {
    Menu {
      ForEach(MediaType.ordered, id: \.self) { type in
        Button(Theme.name(for: type)) { updateDetails(mediaType: type) }
      }
    } label: {
      Text(Theme.name(for: item.mediaType)).font(Theme.sans(13))
    }
    .menuStyle(.button).buttonStyle(.plain).fixedSize()
  }

  private var dot: some View { Text(verbatim: "·").font(Theme.sans(13)) }

  private var creatorText: some View {
    EditableText(
      value: item.creator ?? "", placeholder: String(localized: "Add a creator"),
      font: Theme.sans(13)
    ) { updateDetails(creator: $0) }
  }

  @ViewBuilder private var placeText: some View {
    if let place = item.place {
      dot
      Text(verbatim: place).font(Theme.sans(13)).fixedSize()
    }
  }

  private var header: some View {
    HStack(alignment: .center, spacing: 16) {
      ItemThumbnail(item: item).frame(width: isCompact ? 52 : 64, height: isCompact ? 52 : 64)
        .contentShape(Rectangle())
        .onTapGesture { choosingCover = true }
        .contextMenu { Button("Change Cover…") { choosingCover = true } }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text("Change Cover…"))
        .sheet(isPresented: $choosingCover) {
          CoverPicker(journal: journal, target: .entry(item, collection: collectionID)) {
            choosingCover = false
          }
          .coverPickerSize()
        }
      VStack(alignment: .leading, spacing: 2) {
        // Type · creator · place on one line; when that doesn't fit (a narrow iPhone), the
        // creator gets its own line instead of wrapping in the middle.
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 4) {
            typeMenu
            dot
            creatorText.fixedSize()
            placeText
          }
          VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
              typeMenu
              placeText
            }
            creatorText
          }
        }
        .foregroundStyle(Theme.muted)
        EditableText(
          value: item.title, placeholder: "", font: Theme.sans(isCompact ? 22 : 28, .bold)
        ) {
          updateDetails(title: $0)
        }
      }
      Spacer(minLength: 0)
      CloseButton(action: close)
    }
  }

  private var footer: some View {
    HStack(spacing: 12) {
      // An entry always has content, so deleting it is a 0.7 s hold (the removal rule).
      DeleteEntryButton {
        reportingErrors {
          try journal.deleteItem(item.id)
          close()
        }
      }
      addToCollection
      Spacer()
      // Not now: park it for later. It fades from the list over 7 days; no reminders.
      // Once parked, the same button takes it back out (and the pane stays open).
      if (try? journal.isSavedForLater(item.id)) == true {
        Button("Not later") { reportingErrors { try journal.unsaveForLater(item.id) } }
          .buttonStyle(.plain)
          .font(Theme.sans(15)).foregroundStyle(Theme.muted).padding(.horizontal, 8)
          .frame(minHeight: 44)
      } else {
        Button("Later") {
          reportingErrors {
            try journal.saveForLater(item.id)
            close()
          }
        }
        .buttonStyle(.plain)
        .font(Theme.sans(15)).foregroundStyle(Theme.muted).padding(.horizontal, 8)
        .frame(minHeight: 44)
      }
    }
    .padding(.horizontal, inset)
    .padding(.vertical, isCompact ? 8 : 18)
    .background(Theme.surface)
    .overlay(alignment: .top) { Theme.line.frame(height: 1) }
  }

  @ViewBuilder
  private func fieldGroup(_ title: String.LocalizationValue, kind: FieldKind) -> some View {
    let ids = reflection.fields.filter { $0.kind == kind }.map(\.id)
    if !ids.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        Group {
          if kind == .custom {
            Text(String(localized: title)).font(Theme.sans(13, .semibold))
          } else {
            // Built-in prompts can be renamed for this item by double-clicking them.
            EditableText(
              value: reflection.fields.first { $0.kind == kind }?.prompt
                ?? String(localized: title),
              placeholder: "", font: Theme.sans(13, .semibold)
            ) { reflection.renamePrompt(of: kind, to: $0) }
          }
        }
        .foregroundStyle(Theme.muted)
        .padding(.bottom, 8)
        ForEach(Array(ids.enumerated()), id: \.element) { position, id in
          if let index = reflection.fields.firstIndex(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 0) {
              if kind == .custom {
                TextField(
                  "Your question", text: customPromptBinding(index), axis: .vertical
                )
                .textFieldStyle(.plain)
                .font(Theme.sans(13, .semibold))
                .foregroundStyle(Theme.gold)
                .padding(.top, 10)
              }
              LineField(
                prompt: Self.placeholder(for: kind, position: position),
                text: $reflection.fields[index].answer,
                showsRule: kind != .custom,
                removal: RemovalRule.removal(for: reflection.fields[index])
              ) {
                reflection.fields.removeAll { $0.id == id }
              }
            }
          }
        }
        if kind == .takeaway {
          addButton("Add a takeaway") { insert(ReflectionField(kind: .takeaway), after: .takeaway) }
        }
      }
    }
  }

  /// "+ Add a takeaway", "+ Ask yourself something", "Make this the default for Books".
  private var editActions: some View {
    VStack(alignment: .leading, spacing: 10) {
      if !reflection.fields.contains(where: { $0.kind == .takeaway }) {
        addButton("Add a takeaway") {
          reflection.fields.insert(ReflectionField(kind: .takeaway), at: 0)
        }
      }
      if !reflection.fields.contains(where: { $0.kind == .connection }) {
        addButton("Add the connection question") { reflection.addField(.connection) }
      }
      if !reflection.fields.contains(where: { $0.kind == .review }) {
        addButton("Add a review") { reflection.addField(.review) }
      }
      addButton("Ask yourself something") {
        reflection.fields.append(ReflectionField(kind: .custom, prompt: ""))
      }
      if !((try? journal.isDefaultLayout(reflection, for: item)) ?? true) {
        Button {
          reportingErrors { try journal.makeDefault(reflection, for: item) }
        } label: {
          Text(
            String(
              localized:
                "Make these fields the default for \(Theme.pluralName(or: item.mediaType))")
          )
          .font(Theme.sans(13)).underline().foregroundStyle(Theme.muted)
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
      }
    }
  }

  private func addButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(title, systemImage: "plus").font(Theme.sans(13)).foregroundStyle(Theme.muted)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  /// Inserts after the last field of `kind`, or at the end if there is none.
  private func insert(_ field: ReflectionField, after kind: FieldKind) {
    let position = (reflection.fields.lastIndex { $0.kind == kind }).map { $0 + 1 }
    reflection.fields.insert(field, at: position ?? reflection.fields.endIndex)
  }

  private func customPromptBinding(_ index: Int) -> Binding<String> {
    Binding(
      get: { reflection.fields[index].prompt ?? "" },
      set: { reflection.fields[index].prompt = $0 })
  }

  /// The grey text inside a field (`FieldPlaceholder`), in the app's language.
  static func placeholder(for kind: FieldKind, position: Int) -> String {
    switch FieldPlaceholder(kind: kind, position: position) {
    case .takeaway(let number): String(localized: "Takeaway \(number)")
    case .connection: String(localized: "Connection")
    case .review: String(localized: "Review")
    case .note: String(localized: "Note")
    }
  }

  // MARK: Actions

  /// Title, creator and media type are saved right away when an edit is confirmed (Enter or a
  /// menu choice), like everything else in the pane.
  private func updateDetails(
    title: String? = nil, creator: String? = nil, mediaType: MediaType?? = nil
  ) {
    reportingErrors {
      try journal.updateDetails(
        of: item.id, title: title ?? item.title, creator: creator ?? item.creator,
        mediaType: mediaType ?? item.mediaType)
    }
  }

  /// "Add to Collection": the same menu as a search result's, for this entry.
  private var addToCollection: some View {
    Menu {
      AddToMenuItems(
        journal: journal, subject: .entry(item.id), done: { toasts?.show($0) },
        failed: { errorMessage = String(localized: "That couldn't be saved. Please try again.") },
        newCollection: { namingCollection = true })
    } label: {
      Label("Add to Collection", systemImage: "plus")
        .font(Theme.sans(15)).foregroundStyle(Theme.muted)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .namePrompt("New Collection", isPresented: $namingCollection, confirm: "Create") { name in
      reportingErrors {
        toasts?.show(
          try journal.toggle(.entry(item.id), in: try journal.newCollection(named: name)))
      }
    }
  }

  /// Runs an edit; when it fails, the pane shows "That couldn't be saved".
  private func reportingErrors(_ action: () throws -> Void) {
    do {
      try action()
      errorMessage = nil
    } catch {
      errorMessage = String(localized: "That couldn't be saved. Please try again.")
    }
  }
}

/// A text line that grows with its text, with a rule above and × on the right to remove it.
struct LineField: View {
  let prompt: String
  @Binding var text: String
  var showsRule = true
  /// Click for an empty field, hold for one with content (see `RemovalRule`).
  let removal: Removal
  let remove: () -> Void
  @State private var isHovered = false
  @FocusState private var isFocused: Bool

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      TextField(prompt, text: $text, axis: .vertical)
        .textFieldStyle(.plain)
        .font(Theme.sans(16))
        .lineLimit(1...)
        .focused($isFocused)
      // Only while pointing at the field (or editing it, where there's no pointer), so the
      // pane stays calm.
      RemoveButton(removal: removal, isHovered: isHovered || isFocused, action: remove)
    }
    .padding(.vertical, 12)
    .contentShape(Rectangle())
    .onHover { isHovered = $0 }
    .overlay(alignment: .top) { if showsRule { Theme.line.frame(height: 1) } }
  }
}

/// The cover (or media colour) as a small square in the pane header. The square takes the frame
/// it's given and the picture fills it, cut to its edges: a wide article image would otherwise
/// keep its own width and run under the title.
struct ItemThumbnail: View {
  let item: LoggedItem

  var body: some View {
    Color.clear
      .overlay { CoverImage(url: item.coverURL, mediaType: item.mediaType) }
      .clipShape(RoundedRectangle(cornerRadius: 8))
  }
}

/// A Series entry without an episode (typed, or a show TVmaze doesn't know): which show,
/// season and episode it is.
struct EpisodeFields: View {
  let journal: Journal
  let item: LoggedItem
  @State private var show = ""
  @State private var season = "1"
  @State private var episode = ""

  private var isComplete: Bool {
    !show.trimmingCharacters(in: .whitespaces).isEmpty && (Int(season) ?? 0) > 0
      && (Int(episode) ?? 0) > 0
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Which episode is it?").font(Theme.sans(13, .semibold)).foregroundStyle(Theme.muted)
      TextField("Show", text: $show)
        .textFieldStyle(.plain).font(Theme.sans(14))
        .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 34)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8))
        .onSubmit(save)
      HStack(spacing: 10) {
        number("S", text: $season, name: "Season")
        number("E", text: $episode, name: "Episode")
        Spacer(minLength: 0)
        Button("Set", action: save)
          .buttonStyle(GoldButtonStyle())
          .disabled(!isComplete)
      }
    }
    .padding(14)
    .background(Theme.background, in: RoundedRectangle(cornerRadius: 10))
    .onAppear {
      // A typed series names itself until its show is set; the byline leaves that out.
      if show.isEmpty, let creator = item.byline { show = creator }
    }
  }

  private func number(_ prefix: String, text: Binding<String>, name: LocalizedStringKey)
    -> some View
  {
    HStack(spacing: 4) {
      Text(verbatim: prefix).font(Theme.sans(14, .semibold)).foregroundStyle(Theme.muted)
      TextField("", text: text).textFieldStyle(.plain).font(Theme.sans(14))
        .monospacedDigit()
        .accessibilityLabel(Text(name))
    }
    .padding(.horizontal, 10).frame(width: 64, height: 34)
    .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8))
    .onSubmit(save)
  }

  private func save() {
    guard isComplete, let season = Int(season), let episode = Int(episode) else { return }
    try? journal.setEpisode(of: item.id, show: show, season: season, episode: episode)
  }
}
