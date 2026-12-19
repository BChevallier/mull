import JournalCore
import SwiftUI

/// A voice's picture in a circle: their photo, a podcast's artwork, a show's poster; else their
/// initials on the colour of the medium they're mostly in.
struct VoicePicture: View {
  let person: Person
  let side: CGFloat

  var body: some View {
    StoredCover(url: person.pictureURL, refresh: .clearingWithoutURL) { image in
      ZStack {
        Circle().fill(colour)
        if let image {
          Image(decorative: image, scale: 1).resizable().scaledToFill()
        } else {
          Text(verbatim: Person.initials(of: person.name))
            .font(Theme.sans(side * 0.38, .semibold)).foregroundStyle(Theme.background)
            .minimumScaleFactor(0.5).lineLimit(1).padding(side * 0.12)
        }
      }
      .frame(width: side, height: side)
      .clipShape(Circle())
      .accessibilityHidden(true)
    }
  }

  private var colour: Color {
    Theme.colour(for: person.mainMedium)
  }
}
