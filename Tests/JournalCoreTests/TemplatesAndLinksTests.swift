import Foundation
import Testing

@testable import JournalCore

/// Entry links, template fields and voice merges.
@MainActor
@Suite struct TemplatesAndLinksTests {
  @Test func theLinkIsLeftOutWhenTheCoverCreditAlreadyGoesThere() throws {
    let url = URL(string: "https://podcasts.apple.com/e/1")!
    let item = LoggedItem(
      id: UUID(), title: "Tesla", mediaType: .podcastEpisode, loggedAt: .now, rating: nil,
      creator: "Acquired", coverURL: nil, durationMinutes: nil, isInProgress: false, tags: [],
      coverCredit: CoverCredit(source: .applePodcasts, url: url), link: url)

    #expect(!item.showsLink)
  }

  @Test func theLinkNamesItsSiteWithoutWww() {
    let item = LoggedItem(
      id: UUID(), title: "Essay", mediaType: .article, loggedAt: .now, rating: nil,
      creator: nil, coverURL: nil, durationMinutes: nil, isInProgress: false, tags: [],
      link: URL(string: "https://www.paulgraham.com/greatwork.html"))

    #expect(item.linkSite == "paulgraham.com")
  }

  @Test func addedFieldsGoWhereTheyBelong() {
    var reflection = Reflection(fields: [
      ReflectionField(kind: .takeaway), ReflectionField(kind: .review),
      ReflectionField(kind: .custom, prompt: "Q?"),
    ])

    reflection.addField(.connection)
    reflection.addField(.takeaway)
    #expect(
      reflection.fields.map(\.kind) == [.takeaway, .takeaway, .connection, .review, .custom])

    var noBuiltIns = Reflection(fields: [ReflectionField(kind: .custom, prompt: "Q?")])
    noBuiltIns.addField(.review)
    #expect(noBuiltIns.fields.map(\.kind) == [.review, .custom])
  }

  @Test func mergingKeepsBothCustomHeadings() throws {
    let journal = try makeJournal()
    for name in ["Kubrick", "Stanley Kubrick"] {
      _ = try journal.logItem(
        Candidate(
          title: "A film", creator: name, mediaType: .film, year: nil, coverURL: nil,
          sourceURL: nil, externalID: nil))
    }
    try journal.saveVoiceNote(of: "Kubrick", text: "First.")
    try journal.renameVoiceNoteHeading(of: "Kubrick", to: "On Kubrick")
    try journal.saveVoiceNote(of: "Stanley Kubrick", text: "Second.")
    try journal.renameVoiceNoteHeading(of: "Stanley Kubrick", to: "On Stanley")

    try journal.renameCreator("Stanley Kubrick", to: "Kubrick")

    let note = try journal.voiceNote(of: "Kubrick")
    #expect(note.heading == "On Kubrick")
    #expect(note.text == "First.\n\nOn Stanley\nSecond.")
  }

  @Test func savingTheSameTextChangesNothing() throws {
    let journal = try makeJournal()
    try journal.saveVoiceNote(of: "Kubrick", text: "")

    #expect(try journal.voiceNoteRecord(of: "Kubrick") == nil)
  }
}
