import Foundation
import Testing

@testable import JournalCore

/// A voice's picture, by kind, on recorded answers: a writer's or director's photo from Commons
/// (only free images are there), a podcast's artwork, a TV show's poster; else initials. Looked
/// up once and kept; changeable like covers.
@Suite struct VoicePictureTests {
  /// A Wikidata search finding one person described so, with or without a photo.
  private func person(_ name: String, described: String, photo: String?) -> CollectionEngine {
    let image =
      photo.map { #""P18":[{"mainsnak":{"datavalue":{"type":"string","value":"\#($0)"}}}]"# }
      ?? ""
    return CollectionEngine(
      transport: RoutingTransport([
        (
          "wbsearchentities",
          Data(
            #"{"search":[{"id":"Q7","label":"\#(name)","description":"\#(described)","match":{"type":"label","text":"\#(name)"}}]}"#
              .utf8)
        ),
        ("wbgetentities", Data(#"{"entities":{"Q7":{"id":"Q7","claims":{\#(image)}}}}"#.utf8)),
      ]), languages: ["en"])
  }

  @Test func aWriterHasTheirPhotoFromCommons() async {
    let engine = person("Shannon Messenger", described: "American writer", photo: "Messenger.jpg")
    let picture = await engine.picture(forVoice: "Shannon Messenger", kind: .author)
    #expect(
      picture
        == URL(
          string: "https://commons.wikimedia.org/wiki/Special:FilePath/Messenger.jpg?width=600"))
  }

  @Test func aDirectorHasTheirPhotoFromCommons() async {
    let engine = person("Sidney Lumet", described: "American film director", photo: "Lumet.jpg")
    #expect(await engine.picture(forVoice: "Sidney Lumet", kind: .director) != nil)
  }

  /// No free photo, or nobody described as a writer: no picture (initials), never someone else's.
  @Test func aPersonWithoutAFreePhotoHasNone() async {
    let engine = person("Shannon Messenger", described: "American writer", photo: nil)
    #expect(await engine.picture(forVoice: "Shannon Messenger", kind: .author) == nil)
    let footballer = person("Jan Smit", described: "Dutch footballer", photo: "Smit.jpg")
    #expect(await footballer.picture(forVoice: "Jan Smit", kind: .author) == nil)
  }

  @Test func aPodcastHasItsArtwork() async throws {
    let engine = CollectionEngine(
      transport: RoutingTransport([
        ("entity=podcast&", try fixture("itunes-shows-methods-of-rationality"))
      ]), languages: ["en"])
    let picture = await engine.picture(
      forVoice: "Harry Potter and The Methods of Rationality Audiobook", kind: .host)
    #expect(
      picture
        == URL(
          string:
            "https://is1-ssl.mzstatic.com/image/thumb/Podcasts112/v4/69/05/47/69054727-a4c6-cab6-961b-2cf5582ff031/mza_6775398164239740457.jpg/600x600bb.jpg"
        ))
  }

  @Test func aTVShowHasItsPoster() async throws {
    let engine = CollectionEngine(
      transport: RoutingTransport([("search/shows", try fixture("tvmaze-the-office"))]),
      languages: ["en"])
    #expect(
      await engine.picture(forVoice: "The Office", kind: .creator)
        == URL(string: "https://static.tvmaze.com/uploads/images/medium_portrait/481/1204342.jpg"))
  }

  /// A show only named like it isn't it.
  @Test func aShowNamedOnlyLikeItHasNone() async throws {
    let engine = CollectionEngine(
      transport: RoutingTransport([("search/shows", try fixture("tvmaze-the-office"))]),
      languages: ["en"])
    #expect(await engine.picture(forVoice: "Office Hours", kind: .creator) == nil)
  }

  /// Channels and sites: initials, nothing asked.
  @Test func channelsAndSitesHaveInitials() async {
    let transport = RoutingTransport([])
    let engine = CollectionEngine(transport: transport, languages: ["en"])
    #expect(await engine.picture(forVoice: "Veritasium", kind: .channel) == nil)
    #expect(await engine.picture(forVoice: "The Atlantic", kind: .site) == nil)
    #expect(transport.requested.isEmpty)
  }

  @Test(arguments: [
    ("Shannon Messenger", "SM"), ("Acquired", "A"), ("Dan Carlin's Hardcore History", "DH"),
    ("ursula k. le guin", "UG"), ("  ", ""), ("村上春樹", "村"),
  ])
  func initials(name: String, expected: String) {
    #expect(Person.initials(of: name) == expected)
  }
}

/// Where a voice's picture is kept: looked up once, then shown; a chosen one in its place.
@MainActor
@Suite struct VoicePictureStorageTests {
  private let found = URL(string: "https://example.com/found.jpg")!
  private let chosen = URL(string: "https://example.com/chosen.jpg")!

  private func journalWithMessenger() throws -> Journal {
    let journal = try makeJournal()
    try journal.logItem(
      Candidate(
        title: "Exile", creator: "Shannon Messenger", mediaType: .book, year: 2013,
        coverURL: nil, sourceURL: nil, externalID: nil))
    return journal
  }

  @Test func aVoiceIsLookedUpOnceAndItsPictureKept() throws {
    let journal = try journalWithMessenger()
    #expect(try journal.voicesWithoutPicture().map(\.name) == ["Shannon Messenger"])

    try journal.keepFoundPicture(found, ofVoice: "Shannon Messenger")
    #expect(try journal.people().first?.pictureURL == found)
    #expect(try journal.voicesWithoutPicture().isEmpty)
  }

  @Test func nothingFoundIsKeptToo() throws {
    let journal = try journalWithMessenger()
    try journal.keepFoundPicture(nil, ofVoice: "Shannon Messenger")
    #expect(try journal.voicesWithoutPicture().isEmpty)
    #expect(try journal.people().first?.pictureURL == nil)
  }

  /// Offline, nothing is kept: the voice is asked again next time. Only a real "not found"
  /// is final.
  @Test func anOfflineLookupIsTriedAgainNextTime() async throws {
    let journal = try journalWithMessenger()

    await journal.findVoicePictures(
      using: CollectionEngine(transport: RoutingTransport([]), languages: ["en"]))

    #expect(try journal.voicesWithoutPicture().map(\.name) == ["Shannon Messenger"])
  }

  @Test func aLookupThatFindsNothingIsNotAskedAgain() async throws {
    let journal = try journalWithMessenger()
    let nobody = RoutingTransport([("wbsearchentities", Data(#"{"search":[]}"#.utf8))])

    await journal.findVoicePictures(using: CollectionEngine(transport: nobody, languages: ["en"]))

    #expect(try journal.voicesWithoutPicture().isEmpty)
    #expect(try journal.people().first?.pictureURL == nil)
  }

  @Test func aChosenPictureShowsInsteadAndCanGoBack() throws {
    let journal = try journalWithMessenger()
    try journal.keepFoundPicture(found, ofVoice: "Shannon Messenger")
    try journal.setPicture(chosen, ofVoice: "Shannon Messenger")
    #expect(try journal.people().first?.pictureURL == chosen)
    #expect(try journal.hasChosenPicture(voice: "Shannon Messenger"))

    try journal.setPicture(nil, ofVoice: "Shannon Messenger")
    #expect(try journal.people().first?.pictureURL == found)
  }

  @Test func aVoicesChoicesAreTheirEntriesCovers() throws {
    let journal = try makeJournal()
    let cover = URL(string: "https://example.com/exile.jpg")!
    for title in ["Exile", "Everblaze"] {
      try journal.logItem(
        Candidate(
          title: title, creator: "Shannon Messenger", mediaType: .book, year: nil,
          coverURL: cover, sourceURL: nil, externalID: nil))
    }
    #expect(try journal.pictureChoices(ofVoice: "Shannon Messenger") == [cover])
  }

  /// Renaming a creator carries their picture over.
  @Test func aRenamedVoiceKeepsItsPicture() throws {
    let journal = try journalWithMessenger()
    try journal.keepFoundPicture(found, ofVoice: "Shannon Messenger")
    try journal.renameCreator("Shannon Messenger", to: "S. Messenger")
    #expect(try journal.people().first?.pictureURL == found)
  }
}
