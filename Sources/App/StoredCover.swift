import JournalCore
import SwiftUI

/// What a cover view does when its URL is set or changes. Every case loads a new URL, so a
/// changed cover shows at once.
enum CoverRefresh: CaseIterable {
  /// Loads each new URL; without one, keeps what it shows.
  case onEveryChange
  /// Loads each new URL; without one, shows nothing.
  case clearingWithoutURL

  enum Step: Equatable {
    case keep
    case clear
    case load(URL)
  }

  func step(url: URL?, isShowing: Bool) -> Step {
    guard let url else { return self == .clearingWithoutURL ? .clear : .keep }
    return .load(url)
  }
}

/// A cover from `CoverStore`, in colour or its black-and-white copy: drawn at once when it's
/// already cached (no fade-in, no reload when a card is rebuilt), otherwise loaded. `content`
/// gets `nil` until it arrives.
struct StoredCover<Content: View>: View {
  let url: URL?
  let isGrey: Bool
  let refresh: CoverRefresh
  @ViewBuilder let content: (CGImage?) -> Content
  @State private var image: CGImage?

  init(
    url: URL?, isGrey: Bool = false, refresh: CoverRefresh,
    @ViewBuilder content: @escaping (CGImage?) -> Content
  ) {
    self.url = url
    self.isGrey = isGrey
    self.refresh = refresh
    self.content = content
    _image = State(
      initialValue: url.flatMap {
        isGrey ? CoverStore.shared.cachedGrey(for: $0) : CoverStore.shared.cachedImage(for: $0)
      })
  }

  var body: some View {
    content(image)
      .task(id: Key(url: url, isGrey: isGrey)) {
        switch refresh.step(url: url, isShowing: image != nil) {
        case .keep: break
        case .clear: image = nil
        case .load(let url):
          image =
            isGrey
            ? await CoverStore.shared.grey(for: url) : await CoverStore.shared.image(for: url)
        }
      }
  }

  private struct Key: Hashable {
    let url: URL?
    let isGrey: Bool
  }
}
