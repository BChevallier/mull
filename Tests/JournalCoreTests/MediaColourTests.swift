import Foundation
import Testing

@testable import JournalCore

/// Each medium's colour, changed from its template's dot; one colour per medium.
@MainActor
@Suite struct MediaColourTests {
  @Test func eachMediumStartsWithItsDefault() throws {
    let journal = try makeJournal()

    for type in MediaType.allCases {
      #expect(try journal.colour(of: type) == MediaColours.defaults[type])
    }
    #expect(Set(MediaColours.defaults.values).count == MediaType.allCases.count)
  }

  @Test func aChosenColourIsKept() throws {
    let journal = try makeJournal()
    let teal = try #require(
      MediaColours.palette.first { !MediaColours.defaults.values.contains($0) })

    try journal.setColour(of: .book, to: teal)

    #expect(try journal.colour(of: .book) == teal)
    #expect(try journal.colour(of: .film) == MediaColours.defaults[.film])
  }

  @Test func takingAnotherMediumsColourSwapsThem() throws {
    let journal = try makeJournal()
    let filmBlue = try #require(MediaColours.defaults[.film])
    let bookGold = try #require(MediaColours.defaults[.book])

    try journal.setColour(of: .book, to: filmBlue)

    #expect(try journal.colour(of: .book) == filmBlue)
    #expect(try journal.colour(of: .film) == bookGold)
  }

  @Test func resetGoesBackToTheDefaultAndKeepsColoursApart() throws {
    let journal = try makeJournal()
    let filmBlue = try #require(MediaColours.defaults[.film])
    try journal.setColour(of: .book, to: filmBlue)  // film now has the book's gold

    try journal.resetColour(of: .book)

    #expect(try journal.colour(of: .book) == MediaColours.defaults[.book])
    #expect(try journal.colour(of: .film) == filmBlue)
  }

  @Test func allColoursAtOnce() throws {
    let journal = try makeJournal()
    let teal = try #require(
      MediaColours.palette.first { !MediaColours.defaults.values.contains($0) })
    try journal.setColour(of: .video, to: teal)

    let colours = try journal.mediaColours()

    #expect(colours[.video] == teal)
    #expect(colours.count == MediaType.allCases.count)
  }

  @Test func aBackupCarriesColours() throws {
    let original = try makeJournal()
    let teal = try #require(
      MediaColours.palette.first { !MediaColours.defaults.values.contains($0) })
    try original.setColour(of: .article, to: teal)
    let copy = try makeJournal()

    _ = try copy.restore(from: try original.backupData())

    #expect(try copy.colour(of: .article) == teal)
  }
}
