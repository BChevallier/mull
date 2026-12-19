import JournalCore
import SwiftUI

/// A collection's own cover in a square: the whole cover, centred, never cropped (a poster
/// leaves bands at the sides). In black and white, colour filling it from the top as the
/// collection progresses (`fraction`, 0–1). Without a cover (or when it can't be fetched), a
/// plain square: grey, the collection's colour rising the same way.
struct CollectionCover: View {
  let url: URL?
  let fraction: Double
  let colour: Color
  let size: CGFloat
  /// The collection was reviewed: a gold frame round the cover.
  let isReviewed: Bool
  @State private var images: (colour: CGImage, grey: CGImage)?
  /// The cover was asked for and didn't come.
  @State private var isMissing = false

  init(url: URL?, fraction: Double, colour: Color, size: CGFloat, isReviewed: Bool = false) {
    self.url = url
    self.fraction = fraction
    self.colour = colour
    self.size = size
    self.isReviewed = isReviewed
    let store = CoverStore.shared
    _images = State(
      initialValue: url.flatMap { url in
        guard let colour = store.cachedImage(for: url),
          let grey = store.cachedGrey(for: url, longestSide: Self.greySide)
        else { return nil }
        return (colour, grey)
      })
  }

  /// The grey copy's longest side in pixels: the header's cover at 2×, zoomed in.
  private static let greySide = 360

  private var filled: CGFloat { size * min(max(fraction, 0), 1) }

  var body: some View {
    ZStack(alignment: .top) {
      Theme.unlitSlot
      if let images {
        cover(images.grey)
        cover(images.colour).mask(alignment: .top) { Rectangle().frame(height: filled) }
      } else if url == nil || isMissing {
        colour.frame(height: filled)
      }
    }
    .frame(width: size, height: size)
    .clipShape(RoundedRectangle(cornerRadius: Theme.size(6)))
    .overlay {
      if isReviewed {
        RoundedRectangle(cornerRadius: Theme.size(6))
          .strokeBorder(Theme.gold, lineWidth: Theme.reviewedFrame(side: size))
      }
    }
    .accessibilityHidden(true)
    .task(id: url) {
      // A changed cover loads at once; a removed one leaves the plain square.
      isMissing = false
      guard let url else {
        images = nil
        return
      }
      async let colour = CoverStore.shared.image(for: url)
      async let grey = CoverStore.shared.grey(for: url, longestSide: Self.greySide)
      if let colour = await colour, let grey = await grey {
        images = (colour, grey)
      } else {
        images = nil
        isMissing = true
      }
    }
  }

  private func cover(_ image: CGImage) -> some View {
    Image(decorative: image, scale: 1).resizable().scaledToFit()
      .frame(width: size, height: size)
  }
}
