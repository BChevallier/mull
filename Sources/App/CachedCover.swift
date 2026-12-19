import JournalCore
import SwiftUI

/// A cover from `CoverStore`: shown at once when it's already cached (no fade-in, no reload
/// when a card is rebuilt), otherwise `placeholder` until it arrives. A new URL (a changed
/// cover) loads straight away, the old picture staying until it arrives.
struct CachedCover<Content: View, Placeholder: View>: View {
  let url: URL?
  @ViewBuilder let content: (Image) -> Content
  @ViewBuilder let placeholder: () -> Placeholder

  var body: some View {
    StoredCover(url: url, refresh: .onEveryChange) { image in
      if let image {
        content(Image(decorative: image, scale: 1))
      } else {
        placeholder()
      }
    }
  }
}
