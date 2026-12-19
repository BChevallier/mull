import Foundation
import Testing

@testable import JournalCore

@MainActor
@Suite struct PeopleTests {
  private func journal() throws -> (Journal, FakeClock) {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    func add(
      _ title: String, _ creator: String?, _ type: MediaType, _ minutes: Int?, _ rating: Int?,
      _ takeaway: String = ""
    ) throws {
      let item = try journal.logItem(
        Candidate(
          title: title, creator: creator, mediaType: type, year: nil, coverURL: nil, sourceURL: nil,
          externalID: title, durationMinutes: minutes))
      var reflection = try journal.savedReflection(for: item.id)
      reflection.rating = rating
      reflection.fields[0].answer = takeaway
      try journal.saveReflection(reflection, for: item.id)
      clock.advance(by: 3_600)
    }
    try add("Tesla", "Acquired", .podcastEpisode, 120, 3, "Loans against stock aligned the banks.")
    try add("Visa", "Acquired", .podcastEpisode, 180, 5, "Reinvest profits aggressively.")
    try add("Mistborn", "Brandon Sanderson", .book, 900, 4)
    try add("Typed thing", nil, .article, nil, nil)
    return (journal, clock)
  }

  @Test func groupsItemsByCreatorMostHoursFirst() throws {
    let (journal, _) = try journal()

    let people = try journal.people()

    #expect(people.map(\.name) == ["Brandon Sanderson", "Acquired"])
    let acquired = try #require(people.last)
    #expect(acquired.itemCount == 2)
    #expect(acquired.totalMinutes == 300)
    #expect(acquired.averageRating == 4)
    #expect(acquired.kind == .host)
  }

  /// The medium most of their items are in: the colour of their initials and stars.
  @Test func theirMainMediumIsTheOneMostOfTheirItemsAreIn() throws {
    let (journal, _) = try journal()
    for (title, type) in [("Dune", MediaType.book), ("Dune Messiah", .book), ("Dune", .film)] {
      try journal.logItem(
        Candidate(
          title: title, creator: "Frank Herbert", mediaType: type, year: nil, coverURL: nil,
          sourceURL: nil, externalID: "\(title) \(type)"))
    }

    let herbert = try #require(try journal.people().first { $0.name == "Frank Herbert" })

    #expect(herbert.mainMedium == .book)
  }

  @Test func filtersByKind() throws {
    let (journal, _) = try journal()
    #expect(try journal.people(kind: .author).map(\.name) == ["Brandon Sanderson"])
  }

  @Test func whatYouKeptIsTheirItemsWithTakeawaysNewestFirst() throws {
    let (journal, _) = try journal()

    let kept = try journal.kept(from: "Acquired")

    #expect(kept.map(\.title) == ["Visa", "Tesla"])
    #expect(kept.first?.takeaways == ["Reinvest profits aggressively."])
  }

  @Test func renamingOrMergingMovesAllTheirItems() throws {
    let (journal, _) = try journal()
    try journal.logItem(
      Candidate(
        title: "Nvidia", creator: "Ben Gilbert & David Rosenthal", mediaType: .podcastEpisode,
        year: nil, coverURL: nil, sourceURL: nil, externalID: "n"))

    try journal.renameCreator("Ben Gilbert & David Rosenthal", to: "Acquired")

    #expect(try journal.people().first { $0.name == "Acquired" }?.itemCount == 3)
    #expect(try !journal.people().contains { $0.name == "Ben Gilbert & David Rosenthal" })
  }

  /// The name a renamed person goes by: what was typed, without spaces or line breaks around it.
  @Test func aTypedNameLosesTheSpaceAroundIt() {
    #expect(Journal.creatorName(typed: "  Kubrick \n") == "Kubrick")
    #expect(Journal.creatorName(typed: "Stanley Kubrick") == "Stanley Kubrick")
    #expect(Journal.creatorName(typed: " \n ") == "")
  }
}
