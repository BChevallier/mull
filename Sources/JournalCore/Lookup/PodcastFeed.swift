import Foundation

/// Reads a podcast's RSS feed into its episodes, oldest first. Feeds list every episode (Apple
/// only the newest 200); a few hosts trim old ones.
enum PodcastFeed {
  /// `nil` when the data isn't a feed.
  static func episodes(from data: Data) -> [PodcastEpisode]? { read(data)?.episodes }

  /// The feed's episodes, how many items it lists in all (trailers too, which Apple counts
  /// among a show's episodes), and the show's own artwork (the channel's `itunes:image`, else
  /// its RSS `<image>`). `nil` when the data isn't a feed.
  static func read(_ data: Data) -> (episodes: [PodcastEpisode], listed: Int, artworkURL: URL?)? {
    let reader = Reader()
    let parser = XMLParser(data: data)
    parser.delegate = reader
    guard parser.parse(), reader.sawChannel else { return nil }
    // Stable sort: same-date episodes keep the feed's order.
    let episodes = reader.items.enumerated().sorted {
      let (a, b) = ($0.element.published ?? .distantPast, $1.element.published ?? .distantPast)
      return a != b ? a < b : $0.offset < $1.offset
    }.map(\.element)
    let artwork = (reader.channelArtwork ?? reader.channelImage).flatMap(PodcastFeed.webImage)
    return (episodes, reader.listed, artwork)
  }

  /// "1418" seconds, "45:30" or "1:02:03" → minutes, rounded. `nil` for anything that isn't a
  /// real length ("inf", or ten million seconds and more): feeds are written by anyone.
  static func minutes(_ text: String) -> Int? {
    let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
    guard !parts.isEmpty, parts.count <= 3 else { return nil }
    var seconds = 0.0
    for part in parts {
      guard let value = Double(part), value.isFinite else { return nil }
      seconds = seconds * 60 + value
    }
    return seconds > 0 && seconds < 10_000_000 ? Int((seconds / 60).rounded()) : nil
  }

  /// An image address from the feed, if it is on the web.
  static func webImage(_ text: String) -> URL? {
    URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
      $0.isOnTheWeb ? $0 : nil
    }
  }

  private static let dateFormats = [
    "EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "dd MMM yyyy HH:mm:ss Z",
    "EEE, dd MMM yyyy HH:mm Z",
  ]

  static func date(_ text: String) -> Date? {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    for format in dateFormats {
      formatter.dateFormat = format
      if let date = formatter.date(from: trimmed) { return date }
    }
    return nil
  }

  private final class Reader: NSObject, XMLParserDelegate {
    var items: [PodcastEpisode] = []
    /// Every item, trailers included.
    var listed = 0
    var sawChannel = false
    /// The channel's own `itunes:image`, and its RSS `<image>`'s address.
    var channelArtwork: String?
    var channelImage: String?
    private var inItem = false
    private var inImage = false
    private var text = ""
    private var fields: [String: String] = [:]
    private var enclosure: String?
    private var artwork: String?

    func parser(
      _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
      qualifiedName: String?, attributes: [String: String] = [:]
    ) {
      if name == "channel" { sawChannel = true }
      if name == "item" {
        inItem = true
        fields = [:]
        enclosure = nil
        artwork = nil
      }
      if inItem, name == "enclosure" { enclosure = attributes["url"] }
      if inItem, name == "itunes:image" { artwork = attributes["href"] }
      if !inItem, name == "itunes:image", channelArtwork == nil {
        channelArtwork = attributes["href"]
      }
      if !inItem, name == "image" { inImage = true }
      text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
      text += String(decoding: block, as: UTF8.self)
    }

    func parser(
      _ parser: XMLParser, didEndElement name: String, namespaceURI: String?,
      qualifiedName: String?
    ) {
      if !inItem {
        if name == "image" { inImage = false }
        if inImage, name == "url", channelImage == nil { channelImage = text }
        return
      }
      if name == "item" {
        inItem = false
        listed += 1
        if let episode = makeEpisode() { items.append(episode) }
        return
      }
      if fields[name] == nil { fields[name] = text.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private func makeEpisode() -> PodcastEpisode? {
      guard let title = fields["title"], !title.isEmpty else { return nil }
      // A trailer announces the show; it isn't an episode.
      if fields["itunes:episodeType"]?.lowercased() == "trailer" { return nil }
      let link = fields["link"].flatMap(URL.init(string:)) ?? enclosure.flatMap(URL.init(string:))
      return PodcastEpisode(
        guid: fields["guid"].flatMap { $0.isEmpty ? nil : $0 }, title: title,
        published: fields["pubDate"].flatMap(PodcastFeed.date),
        durationMinutes: fields["itunes:duration"].flatMap(PodcastFeed.minutes), url: link,
        externalID: nil, number: fields["itunes:episode"].flatMap { Int($0) },
        season: fields["itunes:season"].flatMap { Int($0) },
        isBonus: fields["itunes:episodeType"]?.lowercased() == "bonus",
        artworkURL: artwork.flatMap(PodcastFeed.webImage))
    }
  }
}
