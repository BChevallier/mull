import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import JournalCore

/// Covers chosen by hand: a collection's (one of its slots' covers, or a picture of one's own)
/// and an entry's (also another cover the sources offer), shown on every wall the entry lights.
@MainActor
@Suite struct ChosenCoverTests {
  private let first = URL(string: "https://example.com/1.jpg")!
  private let second = URL(string: "https://example.com/2.jpg")!
  private let other = URL(string: "https://example.com/other.jpg")!

  private func show(_ title: String, covers: [URL?]) -> FoundCollection {
    FoundCollection(
      kind: .podcast, title: title, sourceID: "test:\(title)",
      slots: covers.enumerated().map { index, cover in
        CollectionSlot(
          id: "\(title):\(index)", title: "Episode \(index + 1)", mediaType: .podcastEpisode,
          coverURL: cover)
      },
      coverURL: URL(string: "https://example.com/\(title).jpg"))
  }

  private func logEpisode(_ title: String, of show: String, in journal: Journal) throws
    -> LoggedItem
  {
    try journal.logItem(
      Candidate(
        title: title, creator: show, mediaType: .podcastEpisode, year: nil, coverURL: first,
        sourceURL: nil, externalID: nil))
  }

  @Test func aCollectionTakesAChosenCoverAndGoesBackToItsOwn() throws {
    let journal = try makeJournal()
    let id = try journal.addCollection(show("Acquired", covers: [first, second]))

    #expect(try !journal.hasChosenCover(collection: id))
    try journal.setCover(second, ofCollection: id)
    #expect(try journal.collection(id)?.coverURL == second)
    #expect(try journal.hasChosenCover(collection: id))

    try journal.setCover(nil, ofCollection: id)
    #expect(try !journal.hasChosenCover(collection: id))
    #expect(try journal.collection(id)?.coverURL == URL(string: "https://example.com/Acquired.jpg"))
  }

  @Test func aCollectionsChoicesAreItsSlotsCoversOnceEach() throws {
    let journal = try makeJournal()
    let id = try journal.addCollection(
      show("Acquired", covers: [first, nil, second, first]))
    #expect(try journal.coverChoices(ofCollection: id) == [first, second])
  }

  @Test func anEntrysChosenCoverShowsOnItsSlotsOnEveryWall() throws {
    let journal = try makeJournal()
    let acquired = try journal.addCollection(show("Acquired", covers: [first, second]))
    let entry = try logEpisode("Episode 1", of: "Acquired", in: journal)

    try journal.setCover(other, ofEntry: entry.id)
    #expect(try journal.hasChosenCover(entry: entry.id))
    #expect(try journal.item(entry.id)?.coverURL == other)
    let slots = try #require(try journal.collection(acquired)).slots
    #expect(slots.map(\.coverURL) == [other, second])

    try journal.setCover(nil, ofEntry: entry.id)
    #expect(try journal.item(entry.id)?.coverURL == first)
    #expect(try journal.collection(acquired)?.slots.map(\.coverURL) == [first, second])
  }

  @Test func coversAreOfferedOnceEachUpToALimit() {
    #expect(
      Journal.distinctCovers([first, nil, second, first, other], limit: 2) == [first, second])
  }

  @Test func aPictureOfOnesOwnIsKeptAndReadBack() throws {
    let journal = try makeJournal()
    let url = try journal.saveCoverImage(try Self.png())
    #expect(url.scheme == OwnCover.scheme)
    let file = try #require(journal.ownCoverFile(for: url))
    #expect(FileManager.default.fileExists(atPath: file.path))
    #expect(journal.ownCoverFile(for: first) == nil)
  }

  @Test func somethingThatIsntAPictureIsRefused() throws {
    let journal = try makeJournal()
    #expect(throws: JournalError.notAnImage) {
      try journal.saveCoverImage(Data("hello".utf8))
    }
  }

  @Test func chosenCoversSurviveARelaunch() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let location = StoreLocation.file(folder.appending(path: "Journal.store"))
    let (collectionID, entryID, own): (UUID, UUID, URL)
    do {
      let journal = try Journal(location: location)
      collectionID = try journal.addCollection(show("Acquired", covers: [first, second]))
      entryID = try logEpisode("Episode 1", of: "Acquired", in: journal).id
      own = try journal.saveCoverImage(try Self.png())
      try journal.setCover(own, ofCollection: collectionID)
      try journal.setCover(other, ofEntry: entryID)
    }
    let reopened = try Journal(location: location)
    #expect(try reopened.collection(collectionID)?.coverURL == own)
    #expect(try reopened.item(entryID)?.coverURL == other)
    let file = try #require(reopened.ownCoverFile(for: own))
    #expect(FileManager.default.fileExists(atPath: file.path))
  }

  /// A 4 × 6 red PNG.
  static func png() throws -> Data {
    let context = try #require(
      CGContext(
        data: nil, width: 4, height: 6, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 4, height: 6))
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
  }
}
