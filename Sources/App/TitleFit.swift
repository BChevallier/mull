import SwiftUI

/// How much a card title shrinks so its longest word fits on one line. SwiftUI breaks a word
/// that's wider than the line mid-word, which long German titles hit on iPhone.
enum TitleFit {
  static let minimumScale: CGFloat = 0.75

  static func scale(longestWord: CGFloat, available: CGFloat) -> CGFloat {
    guard longestWord > 0, available > 0, longestWord > available else { return 1 }
    return max(minimumScale, available / longestWord)
  }

  /// Words break at spaces and hyphens, so only the parts between them have to fit.
  static func longestWord(in title: String) -> String {
    let words = title.split { (character: Character) in
      character.isWhitespace || character == "-"
    }
    return words.max { $0.count < $1.count }.map(String.init) ?? title
  }
}

/// A card title at `size` that shrinks (down to 3/4) when its longest word wouldn't fit.
struct FittedTitle: View {
  let title: String
  let size: CGFloat
  @State private var wordWidth: CGFloat = 0
  @State private var available: CGFloat = 0

  var body: some View {
    let scale = TitleFit.scale(longestWord: wordWidth, available: available)
    Text(title).font(Theme.sans(size * scale, .semibold))
      .frame(maxWidth: .infinity, alignment: .leading)
      .onGeometryChange(for: CGFloat.self) {
        $0.size.width
      } action: {
        available = $0
      }
      .background {
        // Measured at full size, never shown.
        Text(TitleFit.longestWord(in: title)).font(Theme.sans(size, .semibold))
          .fixedSize().hidden()
          .onGeometryChange(for: CGFloat.self) {
            $0.size.width
          } action: {
            wordWidth = $0
          }
      }
  }
}
