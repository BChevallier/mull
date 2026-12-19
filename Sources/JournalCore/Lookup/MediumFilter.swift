import Foundation

/// The chips that narrow a search to one medium ("All · Books · Films · Series · Podcasts"):
/// which can be chosen, how Tab moves between them, and when the choice goes back to All.
public enum MediumFilter {
  /// The order the chips read in.
  private static let order: [MediaType] = [.book, .film, .series, .podcastEpisode, .video]

  /// All (`nil`), then each medium the search sources can find.
  public static var choices: [MediaType?] {
    let searchable = Set(Lookup.sources.flatMap(\.media))
    return [nil] + order.filter(searchable.contains)
  }

  /// The choice `step` places along (Tab +1, Shift-Tab −1), wrapping around.
  public static func next(after current: MediaType?, in choices: [MediaType?], step: Int)
    -> MediaType?
  {
    guard !choices.isEmpty else { return nil }
    let index = choices.firstIndex(of: current) ?? 0
    return choices[((index + step) % choices.count + choices.count) % choices.count]
  }

  /// Whether a chosen medium still applies after the text changes: yes while refining the same
  /// search (its first word stays), no for a new one (another first word, or an empty field).
  public static func keeps(from old: String, to new: String) -> Bool {
    let first = { (text: String) in TextMatch.words(TextMatch.normalised(text)).first }
    guard let now = first(new) else { return false }
    return first(old) == now
  }
}
