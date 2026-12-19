import SwiftUI

/// View → Zoom In / Zoom Out / Actual Size (⌘+ ⌘− ⌘0). SwiftUI apps don't get zoom for free,
/// so every size in `Theme` is multiplied by this factor. Remembered between launches.
enum Zoom {
  static let key = "zoom"
  static let range: ClosedRange<Double> = 0.7...2.0
  static let step = 0.1

  static var current: CGFloat {
    let stored = UserDefaults.standard.double(forKey: key)
    return CGFloat(stored == 0 ? 1 : stored)
  }

  /// The next zoom level: one step in or out, rounded to a tenth and kept within range.
  static func next(from value: Double, in direction: Int) -> Double {
    let raw = ((value + Double(direction) * step) * 10).rounded() / 10
    return min(range.upperBound, max(range.lowerBound, raw))
  }
}

struct ZoomCommands: Commands {
  @AppStorage(Zoom.key) private var zoom = 1.0

  var body: some Commands {
    CommandGroup(after: .toolbar) {
      Button("Zoom In") { zoom = Zoom.next(from: zoom, in: 1) }
        .keyboardShortcut("+", modifiers: .command)
      Button("Zoom In") { zoom = Zoom.next(from: zoom, in: 1) }
        .keyboardShortcut("=", modifiers: .command)
      Button("Zoom Out") { zoom = Zoom.next(from: zoom, in: -1) }
        .keyboardShortcut("-", modifiers: .command)
      Button("Actual Size") { zoom = 1 }
        .keyboardShortcut("0", modifiers: .command)
    }
  }
}
