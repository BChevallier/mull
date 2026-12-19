import Foundation

/// Each medium's colour (as 0xRRGGBB), chosen from a small palette that reads well on mull's
/// dark background. One colour per medium: taking another medium's colour swaps the two.
public enum MediaColours {
  public static let defaults: [MediaType: Int] = [
    .book: 0xD9A85B, .podcastEpisode: 0xA08AD8, .video: 0xDB7D66, .article: 0x72B892,
    .film: 0x6AA6D6, .series: 0xE07FA6,
  ]

  /// The swatches offered: the defaults first, then four more.
  public static let palette: [Int] = [
    0xD9A85B, 0xA08AD8, 0xDB7D66, 0x72B892, 0x6AA6D6, 0xE07FA6,
    0x5BB8B2, 0xB9B45E, 0xC48C78, 0x8E9DB5,
  ]

  /// "book=D9A85B,film=6AA6D6": only colours that differ from the default.
  static func decode(_ raw: String) -> [MediaType: Int] {
    var colours: [MediaType: Int] = [:]
    for pair in raw.split(separator: ",") {
      let parts = pair.split(separator: "=")
      guard parts.count == 2, let type = MediaType(rawValue: String(parts[0])),
        let hex = Int(parts[1], radix: 16)
      else { continue }
      colours[type] = hex
    }
    return colours
  }

  static func encode(_ colours: [MediaType: Int]) -> String {
    MediaType.allCases.compactMap { type in
      guard let hex = colours[type], hex != defaults[type] else { return nil }
      return "\(type.rawValue)=\(String(hex, radix: 16, uppercase: true))"
    }.joined(separator: ",")
  }
}

extension Journal {
  /// Every medium's colour, defaults filled in.
  public func mediaColours() throws -> [MediaType: Int] {
    _ = changes
    let chosen = MediaColours.decode(try settingsRecord()?.mediaColoursRaw ?? "")
    return MediaColours.defaults.merging(chosen) { $1 }
  }

  public func colour(of type: MediaType) throws -> Int {
    try mediaColours()[type] ?? 0
  }

  /// Gives `type` this colour; a medium that had it takes `type`'s old colour.
  public func setColour(of type: MediaType, to hex: Int) throws {
    var colours = try mediaColours()
    guard let old = colours[type], old != hex else { return }
    if let other = colours.first(where: { $0.key != type && $0.value == hex })?.key {
      colours[other] = old
    }
    colours[type] = hex
    try storeColours(colours)
  }

  /// Back to the medium's default colour (swapping with a medium that has it).
  public func resetColour(of type: MediaType) throws {
    guard let hex = MediaColours.defaults[type] else { return }
    try setColour(of: type, to: hex)
  }

  func storeColours(_ colours: [MediaType: Int]) throws {
    let settings = try settingsRecordCreating()
    settings.mediaColoursRaw = MediaColours.encode(colours)
    try commit()
  }
}
