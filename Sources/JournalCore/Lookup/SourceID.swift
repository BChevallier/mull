import Foundation

/// Where an item or a slot comes from: the prefix of its stored ID ("openlibrary:/works/OL1W",
/// "tvmaze-episode:12"). The raw values are written into journals and backups: never change
/// them.
enum SourceID: String, CaseIterable, Sendable {
  case openLibrary = "openlibrary"
  case appleBooks = "applebooks"
  case wikidata
  case tvmaze
  case tvmazeEpisode = "tvmaze-episode"
  /// A podcast episode by its Apple ID.
  case itunes
  /// A podcast by its Apple ID.
  case itunesShow = "itunes-show"
  /// A podcast episode with neither a GUID nor an Apple ID: by its place in the feed.
  case podcastEpisode = "podcast-episode"
  case youtube
  /// A podcast episode by its feed's GUID.
  case guid
  /// A page known only by its address.
  case link

  /// The stored ID for this source's `value`: "wikidata:Q42".
  func id(_ value: some CustomStringConvertible) -> String { "\(rawValue):\(value)" }

  /// "wikidata:", for telling whether a stored ID is this source's.
  var prefix: String { rawValue + ":" }

  /// What follows this source's prefix in a stored ID ("tvmaze:169" → "169"); `nil` when the ID
  /// is another source's.
  func value(in externalID: String) -> String? {
    externalID.hasPrefix(prefix) ? String(externalID.dropFirst(prefix.count)) : nil
  }

  /// The source of a stored ID; `nil` for one without a known prefix.
  init?(of externalID: String?) {
    guard let name = externalID?.split(separator: ":", maxSplits: 1).first else { return nil }
    self.init(rawValue: String(name))
  }
}
