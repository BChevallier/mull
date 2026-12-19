import Foundation
import Testing

@testable import JournalCore

/// What I think of a voice in general: free text with a heading I can rename.
@MainActor
@Suite struct VoiceNoteTests {
  private func film(_ journal: Journal, by director: String = "Stanley Kubrick") throws {
    _ = try journal.logItem(
      Candidate(
        title: "The Shining", creator: director, mediaType: .film, year: 1980, coverURL: nil,
        sourceURL: nil, externalID: nil))
  }

  @Test func aVoiceStartsWithEmptyNotes() throws {
    let journal = try makeJournal()
    try film(journal)

    let note = try journal.voiceNote(of: "Stanley Kubrick")

    #expect(note.heading == "Notes")
    #expect(note.text.isEmpty)
  }

  @Test func notesAndTheirHeadingAreKept() throws {
    let journal = try makeJournal()
    try film(journal)

    try journal.saveVoiceNote(of: "Stanley Kubrick", text: "Cold, precise, never boring.")
    try journal.renameVoiceNoteHeading(of: "Stanley Kubrick", to: "On Kubrick")

    let note = try journal.voiceNote(of: "Stanley Kubrick")
    #expect(note.text == "Cold, precise, never boring.")
    #expect(note.heading == "On Kubrick")
    try journal.renameVoiceNoteHeading(of: "Stanley Kubrick", to: "  ")
    #expect(try journal.voiceNote(of: "Stanley Kubrick").heading == "Notes")
  }

  @Test func renamingAVoiceKeepsItsNotes() throws {
    let journal = try makeJournal()
    try film(journal)
    try journal.saveVoiceNote(of: "Stanley Kubrick", text: "Cold, precise.")

    try journal.renameCreator("Stanley Kubrick", to: "Kubrick")

    #expect(try journal.voiceNote(of: "Kubrick").text == "Cold, precise.")
    #expect(try journal.voiceNote(of: "Stanley Kubrick").text.isEmpty)
  }

  @Test func mergingTwoVoicesKeepsBothNotes() throws {
    let journal = try makeJournal()
    try film(journal, by: "Kubrick")
    try film(journal, by: "Stanley Kubrick")
    try journal.saveVoiceNote(of: "Kubrick", text: "First thought.")
    try journal.saveVoiceNote(of: "Stanley Kubrick", text: "Second thought.")

    try journal.renameCreator("Stanley Kubrick", to: "Kubrick")

    #expect(try journal.voiceNote(of: "Kubrick").text == "First thought.\n\nSecond thought.")
  }

  @Test func notesGoIntoTheVoicesVaultNote() throws {
    let journal = try makeJournal()
    try film(journal)
    try journal.saveVoiceNote(of: "Stanley Kubrick", text: "Cold, precise.")
    try journal.renameVoiceNoteHeading(of: "Stanley Kubrick", to: "On Kubrick")

    let person = try #require(
      try journal.exportVault().first { $0.path == "People/Stanley Kubrick.md" })

    #expect(person.contents.contains("## On Kubrick\nCold, precise."))
  }

  @Test func aBackupCarriesNotes() throws {
    let original = try makeJournal()
    try film(original)
    try original.saveVoiceNote(of: "Stanley Kubrick", text: "Cold, precise.")
    try original.renameVoiceNoteHeading(of: "Stanley Kubrick", to: "On Kubrick")
    let copy = try makeJournal()

    _ = try copy.restore(from: try original.backupData())

    let note = try copy.voiceNote(of: "Stanley Kubrick")
    #expect(note.text == "Cold, precise.")
    #expect(note.heading == "On Kubrick")
  }

}
