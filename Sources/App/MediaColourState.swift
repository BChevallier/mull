import JournalCore
import Observation

/// The journal's media colours, mirrored for `Theme.colour(for:)`, which views call without a
/// journal at hand. Views reading a colour redraw when it changes.
@MainActor
@Observable
final class MediaColourState {
  static let shared = MediaColourState()
  var colours: [MediaType: Int] = MediaColours.defaults

  /// Copies the journal's colours (at launch and after each change).
  func load(from journal: Journal) {
    if let current = try? journal.mediaColours(), current != colours { colours = current }
  }
}
