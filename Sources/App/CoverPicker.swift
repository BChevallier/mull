import JournalCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// What a cover is being chosen for.
enum CoverTarget: Identifiable, Equatable {
  /// A collection's own cover.
  case collection(UUID)
  /// An entry's cover; `collection` is the wall it was opened from, whose slots' covers are
  /// offered too.
  case entry(LoggedItem, collection: UUID?)
  /// A voice's picture.
  case voice(String)

  var id: String {
    switch self {
    case .collection(let id): "collection:\(id)"
    case .entry(let item, _): "entry:\(item.id)"
    case .voice(let name): "voice:\(name)"
    }
  }
}

/// Choosing a cover or a voice's picture: one of the collection's slots' covers (a voice's:
/// their entries'), another the sources offer (an entry), an image file (Mac) or a photo
/// (iPhone); or back to its own.
struct CoverPicker: View {
  let journal: Journal
  let target: CoverTarget
  /// Fixed sources for tests and renders; `nil` means the live ones.
  var lookup: Lookup?
  let close: () -> Void

  @State private var sourceCovers: [URL] = []
  @State private var isSearching = false
  @State private var importing = false
  @State private var photo: PhotosPickerItem?
  @State private var errorMessage: String?
  @Environment(\.horizontalSizeClass) private var sizeClass

  private var isCompact: Bool { sizeClass == .compact }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .firstTextBaseline) {
        Group {
          if case .voice = target { Text("Choose a picture") } else { Text("Choose a cover") }
        }
        .font(Theme.sans(isCompact ? 22 : 24, .bold))
        Spacer()
        CloseButton(action: close)
      }
      .padding(.horizontal, inset).padding(.top, inset).padding(.bottom, 16)
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          ownPictureButton
          if let errorMessage {
            Text(errorMessage).font(Theme.note).foregroundStyle(Theme.gold)
          }
          if case .entry = target {
            section("From the sources") {
              if sourceCovers.isEmpty {
                if isSearching {
                  LoadingRing()
                } else {
                  Text("No other covers found.").font(Theme.note).foregroundStyle(Theme.muted)
                }
              } else {
                grid(sourceCovers)
              }
            }
          }
          if !collectionCovers.isEmpty {
            if case .voice = target {
              section("From their entries") { grid(collectionCovers) }
            } else {
              section("From this collection") { grid(collectionCovers) }
            }
          }
          if hasChosenCover {
            Button(resetTitle) { choose(nil) }
              .buttonStyle(.plain).font(Theme.sans(13)).foregroundStyle(Theme.muted)
          }
        }
        .padding(.horizontal, inset).padding(.bottom, inset)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .background(Theme.surface).foregroundStyle(Theme.ink)
    .frame(minWidth: isCompact ? nil : 520, minHeight: isCompact ? nil : 480)
    // Not while the file panel is open: the image being chosen would be lost.
    .closesOnClickOutside { if !importing { close() } }
    .task { await findSourceCovers() }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.image]) { result in
      guard case .success(let file) = result else { return }
      let scoped = file.startAccessingSecurityScopedResource()
      defer { if scoped { file.stopAccessingSecurityScopedResource() } }
      keep(try? Data(contentsOf: file))
    }
    .onChange(of: photo) {
      guard let photo else { return }
      Task { keep(try? await photo.loadTransferable(type: Data.self)) }
    }
  }

  private var inset: CGFloat { isCompact ? 22 : 32 }

  // MARK: Parts

  /// iPhone: a photo from the library. Mac: an image file.
  @ViewBuilder private var ownPictureButton: some View {
    // Both titles stay in every build, so the strings check (run on the Mac build) sees them.
    let title: LocalizedStringKey =
      Self.picksPhotos ? "Choose a Photo…" : "Choose an Image File…"
    #if os(iOS)
      PhotosPicker(selection: $photo, matching: .images) {
        Label(title, systemImage: "photo")
      }
      .buttonStyle(.plain).font(Theme.sans(14, .semibold)).foregroundStyle(Theme.gold)
    #else
      Button {
        importing = true
      } label: {
        Label(title, systemImage: "photo")
      }
      .buttonStyle(.plain).font(Theme.sans(14, .semibold)).foregroundStyle(Theme.gold)
    #endif
  }

  #if os(iOS)
    private static let picksPhotos = true
  #else
    private static let picksPhotos = false
  #endif

  private func section(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View)
    -> some View
  {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(Theme.sans(13, .semibold)).foregroundStyle(Theme.muted)
      content()
    }
  }

  private func grid(_ covers: [URL]) -> some View {
    let side = Theme.size(isCompact ? 96 : 104)
    return LazyVGrid(
      columns: [GridItem(.adaptive(minimum: side, maximum: side), spacing: 10)],
      alignment: .leading, spacing: 10
    ) {
      ForEach(covers, id: \.self) { url in
        Button {
          choose(url)
        } label: {
          SlotCover(url: url, isLit: true)
            .frame(width: side, height: side)
            .background(Theme.raised)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay {
              if url == current {
                RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.gold, lineWidth: 2)
              }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Cover"))
        .accessibilityAddTraits(url == current ? .isSelected : [])
      }
    }
  }

  // MARK: State

  private var resetTitle: LocalizedStringKey {
    if case .voice = target { "Use the one found" } else { "Use its own cover" }
  }

  /// The covers to choose among: the collection's slots', or a voice's entries'.
  private var collectionCovers: [URL] {
    switch target {
    case .collection(let id), .entry(_, collection: let id?):
      (try? journal.coverChoices(ofCollection: id)) ?? []
    case .entry(_, collection: nil): []
    case .voice(let name): (try? journal.pictureChoices(ofVoice: name)) ?? []
    }
  }

  /// The cover showing now.
  private var current: URL? {
    switch target {
    case .collection(let id): (try? journal.collection(id))?.coverURL
    case .entry(let item, _): (try? journal.item(item.id))?.coverURL
    case .voice(let name): (try? journal.people())?.first { $0.name == name }?.pictureURL
    }
  }

  private var hasChosenCover: Bool {
    switch target {
    case .collection(let id): (try? journal.hasChosenCover(collection: id)) ?? false
    case .entry(let item, _): (try? journal.hasChosenCover(entry: item.id)) ?? false
    case .voice(let name): (try? journal.hasChosenPicture(voice: name)) ?? false
    }
  }

  /// An entry's other covers: what the sources find for its title, in the same medium.
  private func findSourceCovers() async {
    guard case .entry(let item, _) = target else { return }
    isSearching = true
    defer { isSearching = false }
    let lookup = self.lookup ?? Lookup.live
    let query = [item.title, item.creator].compactMap { $0 }.joined(separator: " ")
    for await found in lookup.searchAsItArrives(query, medium: item.mediaType) {
      guard !Task.isCancelled else { return }
      sourceCovers = Journal.distinctCovers(found.candidates.map(\.coverURL), limit: 12)
    }
  }

  private func keep(_ data: Data?) {
    guard let data, let url = try? journal.saveCoverImage(data) else {
      errorMessage = String(localized: "That picture couldn't be read.")
      return
    }
    choose(url)
  }

  private func choose(_ url: URL?) {
    do {
      switch target {
      case .collection(let id): try journal.setCover(url, ofCollection: id)
      case .entry(let item, _): try journal.setCover(url, ofEntry: item.id)
      case .voice(let name): try journal.setPicture(url, ofVoice: name)
      }
      close()
    } catch {
      // Stays open: the choice can be made again.
      errorMessage = String(localized: "That couldn't be saved. Please try again.")
    }
  }
}

extension View {
  /// The picker's sheet: half the screen on iPhone (pull up for more), its own size on Mac.
  func coverPickerSize() -> some View {
    #if os(iOS)
      presentationDetents([.medium, .large])
    #else
      self
    #endif
  }
}
