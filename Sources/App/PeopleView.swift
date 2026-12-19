import JournalCore
import SwiftUI

/// People: everything grouped by who made it, most hours first (not labelled). Drag one card onto another
/// to merge two names for the same person.
struct PeopleView: View {
  let journal: Journal
  let columns: Int
  @Binding var selection: String?
  @State private var kind: CreatorKind?
  /// A merge that couldn't be saved: said, not swallowed.
  @State private var mergeFailed = false

  var body: some View {
    let people = (try? journal.people(kind: kind)) ?? []
    VStack(alignment: .leading, spacing: 18) {
      Text("The voices you learn from").font(Theme.serif(32)).minimumScaleFactor(0.8)
      ScrollView(.horizontal) {
        HStack(spacing: 8) {
          chip(nil, String(localized: "Everyone"))
          ForEach(CreatorKind.allCases, id: \.self) { kind in chip(kind, Self.name(kind)) }
        }
      }
      .scrollIndicators(.hidden)
      if mergeFailed {
        Text("Those voices couldn't be merged. Please try again.")
          .font(Theme.note).foregroundStyle(Theme.gold)
      }
      if people.isEmpty {
        Text("Nobody here yet. Creators appear as you add books, episodes, videos and articles.")
          .foregroundStyle(Theme.muted)
      }
      LazyVGrid(
        columns: Array(
          repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: max(2, columns - 1)
        ),
        spacing: 14
      ) {
        ForEach(people) { person in
          PersonCard(person: person, isSelected: selection == person.name)
            .onTapGesture { selection = selection == person.name ? nil : person.name }
            .draggable(person.name)
            .dropDestination(for: String.self) { names, _ in
              do {
                for name in names where name != person.name {
                  try journal.renameCreator(name, to: person.name)
                }
                mergeFailed = false
                return true
              } catch {
                mergeFailed = true
                return false
              }
            }
        }
      }
    }
    .task(id: people.map(\.name)) { await findPictures() }
  }

  /// Asks the sources for each voice without a picture yet. Not in tests and renders: they
  /// stay offline.
  private func findPictures() async {
    guard !MullApp.isTestHost else { return }
    await journal.findVoicePictures(using: CollectionEngine())
  }

  private func chip(_ value: CreatorKind?, _ label: String) -> some View {
    let isOn = kind == value
    return Button(label) { kind = value }
      .buttonStyle(.plain).font(Theme.sans(13, isOn ? .semibold : .regular))
      .fixedSize()
      .padding(.horizontal, 13).padding(.vertical, 6)
      .foregroundStyle(isOn ? Theme.background : Theme.muted)
      .background(isOn ? Theme.ink : .clear, in: Capsule())
      .overlay(Capsule().strokeBorder(isOn ? .clear : Theme.line))
  }

  /// "Authors" for the filter chips.
  static func name(_ kind: CreatorKind) -> String { names(kind).plural }

  /// "1 entry", "12 entries".
  static func entries(_ count: Int) -> String {
    count == 1 ? String(localized: "1 entry") : String(localized: "\(count) entries")
  }

  /// "Author": what one voice is.
  static func singular(_ kind: CreatorKind) -> String { names(kind).singular }

  private static func names(_ kind: CreatorKind) -> (plural: String, singular: String) {
    switch kind {
    case .author: (String(localized: "Authors"), String(localized: "Author"))
    case .host:
      (
        String(localized: "Podcasts", comment: "Voices filter: podcasts (their hosts)"),
        String(localized: "Podcast", comment: "Singular: a podcast as a voice")
      )
    case .channel: (String(localized: "Channels"), String(localized: "Channel"))
    case .site: (String(localized: "Sites"), String(localized: "Site"))
    case .director: (String(localized: "Directors"), String(localized: "Director"))
    case .creator:
      (
        String(localized: "Series", comment: "People filter: series, each its own creator"),
        String(localized: "Series (one)", defaultValue: "Series", comment: "Singular")
      )
    }
  }
}

struct PersonCard: View {
  let person: Person
  let isSelected: Bool
  @Environment(\.horizontalSizeClass) private var sizeClass

  private var kindText: some View {
    Text(PeopleView.singular(person.kind)).font(Theme.sans(12)).foregroundStyle(Theme.muted)
      .lineLimit(1)
  }

  @ViewBuilder private var stars: some View {
    if let rating = person.averageRating {
      Text(Theme.stars(Int(rating.rounded()))).font(Theme.sans(12)).tracking(1)
        .foregroundStyle(Theme.colour(for: person.mainMedium))
        .fixedSize()
    }
  }

  /// iPhone: one format for every card (two lines kept for the name, numbers under the bars),
  /// so the grid reads as rows of equal cards.
  private var isCompact: Bool { sizeClass == .compact }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      // The picture, then kind and stars on one line; on a narrow card the stars go under the
      // kind (never wrap).
      HStack(alignment: .center, spacing: 10) {
        VoicePicture(person: person, side: Theme.size(isCompact ? 34 : 40))
        ViewThatFits(in: .horizontal) {
          HStack {
            kindText
            Spacer()
            stars
          }
          VStack(alignment: .leading, spacing: 4) {
            kindText
            stars
          }
        }
      }
      Text(person.name).font(Theme.sans(isCompact ? 17 : 19, .bold))
        .lineLimit(2, reservesSpace: isCompact)
      // Bars and numbers side by side when they fit, else the numbers go under the bars
      // (instead of "117 h" wrapping onto its own line).
      if isCompact {
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 3) { bars }
          metaText
        }
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 3) {
            bars
            Spacer()
            metaText
          }
          VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 3) { bars }
            metaText
          }
        }
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, minHeight: Theme.size(112), alignment: .topLeading)
    .background(isSelected ? Theme.raised : Theme.surface, in: RoundedRectangle(cornerRadius: 14))
    .overlay(
      RoundedRectangle(cornerRadius: 14).strokeBorder(
        isSelected ? Theme.gold : .clear, lineWidth: 1.5)
    )
    .contentShape(RoundedRectangle(cornerRadius: 14))
  }

  @ViewBuilder
  private var bars: some View {
    ForEach(MediaType.ordered, id: \.self) { type in
      if let count = person.mediaCounts[type] {
        Capsule().fill(Theme.colour(for: type))
          .frame(width: CGFloat(min(count, 8)) * 6 + 6, height: 6)
      }
    }
  }

  private var metaText: some View {
    Text(meta).font(Theme.sans(12)).foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
  }

  private var meta: String {
    let entries = PeopleView.entries(person.itemCount)
    guard person.totalMinutes > 0 else { return entries }
    return "\(entries) · \(Theme.duration(person.totalMinutes))"
  }
}

/// The selected person: what you kept from them, newest first. Double-click the name to rename.
struct PersonPane: View {
  let journal: Journal
  let person: Person
  let rename: (String) -> Void
  let close: () -> Void
  /// Opens an entry in the library.
  var open: (UUID) -> Void = { _ in }
  @State private var choosingPicture = false

  var body: some View {
    let kept = (try? journal.kept(from: person.name)) ?? []
    VStack(alignment: .leading, spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          HStack(alignment: .top, spacing: 16) {
            VoicePicture(person: person, side: Theme.size(56))
              .contentShape(Circle())
              .onTapGesture { choosingPicture = true }
              .contextMenu { Button("Change Picture…") { choosingPicture = true } }
              .accessibilityHidden(false)
              .accessibilityAddTraits(.isButton)
              .accessibilityLabel(Text("Change Picture…"))
              .sheet(isPresented: $choosingPicture) {
                CoverPicker(journal: journal, target: .voice(person.name)) {
                  choosingPicture = false
                }
                .coverPickerSize()
              }
            VStack(alignment: .leading, spacing: 4) {
              Text(summary).font(Theme.sans(13)).foregroundStyle(Theme.muted)
              EditableText(value: person.name, placeholder: "", font: Theme.sans(30, .bold)) {
                rename($0)
              }
              if let credit = CoverCredit.forPicture(person.pictureURL) {
                CoverCreditLink(credit: credit)
              }
            }
            Spacer()
            CloseButton(action: close)
          }
          if !kept.isEmpty { KeptList(kept: kept) }
          VoiceNotes(journal: journal, name: person.name)
          EntryList(entries: (try? journal.voiceEntries(person.name)) ?? [], open: open)
        }
        .padding(.horizontal, 34).padding(.vertical, 38)
      }
      footer
    }
    .background {
      Rectangle().fill(Theme.surface).paneShadow()
        .ignoresSafeArea()
    }
    .overlay(alignment: .leading) { Theme.raised.frame(width: 1).ignoresSafeArea() }
  }

  private var footer: some View {
    // On iPhone the sheet covers the cards, so merging by dragging is a Mac/iPad thing.
    Text(
      InputStyle.current == .touch
        ? "Tap the name to rename"
        : "Double-click the name to rename · drag another card onto this voice to merge"
    )
    .font(Theme.sans(12)).foregroundStyle(Theme.faint)
    .padding(.horizontal, 34).padding(.bottom, 20)
  }

  private var summary: String {
    var parts = [
      PeopleView.singular(person.kind), PeopleView.entries(person.itemCount),
    ]
    if person.totalMinutes > 0 { parts.append(Theme.duration(person.totalMinutes)) }
    if let rating = person.averageRating {
      parts.append(String(localized: "avg \(Theme.stars(Int(rating.rounded())))"))
    }
    return parts.joined(separator: " · ")
  }
}

/// What I think of a voice in general: free text saved as typed, under a heading that can be
/// renamed for this voice (double-click, or tap on iPhone).
struct VoiceNotes: View {
  let journal: Journal
  let name: String
  @State private var text = ""

  var body: some View {
    let note = (try? journal.voiceNote(of: name)) ?? VoiceNote()
    VStack(alignment: .leading, spacing: 6) {
      EditableText(
        value: note.heading == VoiceNote.defaultHeading
          ? String(localized: "Notes") : note.heading,
        placeholder: "", font: Theme.sans(13, .semibold)
      ) { try? journal.renameVoiceNoteHeading(of: name, to: $0) }
      .foregroundStyle(Theme.muted)
      TextField("Any thoughts?", text: $text, axis: .vertical)
        .textFieldStyle(.plain).font(Theme.sans(15))
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        .onChange(of: text) { _, new in try? journal.saveVoiceNote(of: name, text: new) }
    }
    .padding(.top, 8)
    // The stored note is the truth: a merge or rename changes it under the open page.
    .onAppear { text = note.text }
    .onChange(of: note.text) { _, stored in if stored != text { text = stored } }
    .onChange(of: name) { _, _ in text = note.text }
  }
}

/// What you kept from a voice: one folded row per entry (title and rating, then the date and
/// how many takeaways). Tapping a row folds its takeaways out.
struct KeptList: View {
  let kept: [KeptItem]
  @State private var open: Set<UUID> = []

  var body: some View {
    Text("What you kept from them").font(Theme.sans(13, .semibold))
      .foregroundStyle(Theme.muted).padding(.top, 8)
    ForEach(kept) { item in
      FoldingRow(
        isOpen: open.contains(item.id), date: item.loggedAt, takeaways: item.takeaways,
        toggle: { toggle(item.id) }
      ) {
        Text(item.title).font(Theme.sans(12, .semibold))
          .foregroundStyle(Theme.colour(for: item.mediaType)).lineLimit(1)
        Spacer(minLength: 8)
        RatingStars(rating: item.rating)
      }
    }
  }

  private func toggle(_ id: UUID) {
    withAnimation(.easeOut(duration: 0.15)) {
      if open.contains(id) { open.remove(id) } else { open.insert(id) }
    }
  }
}

/// A row whose takeaways fold out: the given first line, then "date · n takeaways ⌄".
struct FoldingRow<FirstLine: View>: View {
  let isOpen: Bool
  let date: Date
  let takeaways: [String]
  let toggle: () -> Void
  @ViewBuilder let firstLine: () -> FirstLine

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .firstTextBaseline, spacing: 8) { firstLine() }
      HStack(spacing: 6) {
        Text(date.formatted(.dateTime.day().month(.abbreviated).year()))
        if !takeaways.isEmpty {
          Text(verbatim: "·")
          Text(takeaways.count == 1 ? "1 takeaway" : "\(takeaways.count) takeaways")
          Image(systemName: "chevron.down").font(Theme.icon(8, .semibold))
            .rotationEffect(.degrees(isOpen ? 180 : 0))
        }
      }
      .font(Theme.sans(11)).foregroundStyle(Theme.faint)
      if isOpen {
        ForEach(takeaways, id: \.self) { takeaway in
          Text(takeaway).font(Theme.sans(15)).padding(.top, 4)
        }
      }
    }
    .padding(.vertical, 10)
    .contentShape(Rectangle())
    .onTapGesture { if !takeaways.isEmpty { toggle() } }
    .overlay(alignment: .top) { Theme.line.frame(height: 1) }
  }
}

/// Every entry from a voice: type colour, title and rating, then the date. Tapping opens it.
struct EntryList: View {
  let entries: [VoiceEntry]
  let open: (UUID) -> Void

  var body: some View {
    Text("Entries").font(Theme.sans(13, .semibold))
      .foregroundStyle(Theme.muted).padding(.top, 8)
    VStack(alignment: .leading, spacing: 0) {
      ForEach(entries) { entry in
        Button {
          open(entry.id)
        } label: {
          // Title and stars on the first line, the date quietly under the title.
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(Theme.colour(for: entry.mediaType)).frame(width: 7, height: 7)
              .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            VStack(alignment: .leading, spacing: 3) {
              HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.title).font(Theme.sans(14)).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 8)
                RatingStars(rating: entry.rating)
              }
              Text(entry.loggedAt.formatted(.dateTime.day().month(.abbreviated).year()))
                .font(Theme.sans(11)).foregroundStyle(Theme.faint)
            }
          }
          .padding(.vertical, 9)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
      }
    }
  }
}
