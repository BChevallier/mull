import Foundation
import ImageIO

/// Covers chosen by hand: a collection's and an entry's.
extension Journal {
  /// Shows `url` as the collection's cover; `nil` goes back to its own.
  public func setCover(_ url: URL?, ofCollection id: UUID) throws {
    try collectionRecord(id: id)?.chosenCoverURLString = url?.absoluteString
    try commit()
  }

  /// Shows `url` as the entry's cover, on its slots on every wall too; `nil` goes back to its
  /// own.
  public func setCover(_ url: URL?, ofEntry id: UUID) throws {
    try itemRecord(id).chosenCoverURLString = url?.absoluteString
    try commit()
  }

  /// The covers a collection's own can be changed to: its slots', once each, in wall order.
  public func coverChoices(ofCollection id: UUID) throws -> [URL] {
    Self.distinctCovers((try collection(id)?.slots ?? []).map(\.coverURL))
  }

  /// Each cover once, in order, at most `limit`.
  public nonisolated static func distinctCovers(_ covers: [URL?], limit: Int = .max) -> [URL] {
    var seen = Set<URL>()
    return Array(covers.compactMap { $0 }.filter { seen.insert($0).inserted }.prefix(limit))
  }

  /// A cover was chosen for the collection by hand (it can go back to its own).
  public func hasChosenCover(collection id: UUID) throws -> Bool {
    try collectionRecord(id: id)?.chosenCoverURLString != nil
  }

  /// A cover was chosen for the entry by hand (it can go back to its own).
  public func hasChosenCover(entry id: UUID) throws -> Bool {
    try itemRecord(id).chosenCoverURLString != nil
  }

  /// Keeps a picture of one's own (an image file, a photo) and returns the URL to choose it by.
  public func saveCoverImage(_ data: Data) throws -> URL {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      CGImageSourceGetCount(source) > 0, let type = CGImageSourceGetType(source)
    else { throw JournalError.notAnImage }
    let fileExtension = (type as String).split(separator: ".").last.map(String.init) ?? "img"
    let name = "\(UUID().uuidString).\(fileExtension)"
    try FileManager.default.createDirectory(at: ownCoversFolder, withIntermediateDirectories: true)
    try data.write(to: ownCoversFolder.appending(path: name), options: .atomic)
    return OwnCover.url(named: name)
  }

  /// The file behind a picture of one's own; `nil` for any other cover.
  public func ownCoverFile(for url: URL) -> URL? {
    OwnCover.fileName(of: url).map { ownCoversFolder.appending(path: $0) }
  }
}

/// A picture of one's own chosen as a cover: `mull-cover:<file name>`, a file in the journal's
/// `ownCoversFolder` (a file URL would break when the app's container moves).
public enum OwnCover {
  public static let scheme = "mull-cover"

  static func url(named name: String) -> URL { URL(string: "\(scheme):\(name)")! }

  /// The file's name in the folder; `nil` for any other cover.
  static func fileName(of url: URL) -> String? {
    guard url.scheme == scheme else { return nil }
    let name = String(url.absoluteString.dropFirst(scheme.count + 1))
    return name.isEmpty || name.contains("/") ? nil : name
  }
}

extension ItemRecord {
  /// The cover to show: the one chosen by hand, else its own.
  var coverURL: URL? {
    (chosenCoverURLString ?? coverURLString).flatMap(URL.init(string:))
  }
  var chosenCoverURL: URL? { chosenCoverURLString.flatMap(URL.init(string:)) }
}
