import Foundation
import Testing

@testable import JournalCore

/// Hits that match nothing aren't shown. The bar is loose: a wrong hit shown costs
/// little, a right one dropped costs a lot. A medium may show nothing.
@Suite struct MinimumMatchTests {
  private func hit(
    _ title: String, _ type: MediaType = .book, by creator: String? = "Someone",
    alsoKnownAs: [String] = []
  ) -> Candidate {
    Candidate(
      title: title, creator: creator, mediaType: type, year: nil, coverURL: nil, sourceURL: nil,
      externalID: "\(type.rawValue):\(title)", alsoKnownAs: alsoKnownAs)
  }

  private func shown(_ query: String, _ hits: [Candidate]) async -> [String] {
    await Lookup(sources: [FixedSource(result: .success(hits))]).search(query).candidates
      .map(\.title)
  }

  @Test func aTitleSharingNoWordIsNotShown() async {
    let titles = await shown("atomic habits", [hit("Atomic Habits"), hit("The Power of Now")])

    #expect(titles == ["Atomic Habits"])
  }

  /// "war and peace": "war" and "peace" count, "and" doesn't; one of the two is half.
  @Test func halfTheTypedWordsAreEnough() async {
    let titles = await shown(
      "war and peace",
      [hit("Peace Talks"), hit("War and Peace"), hit("And Then There Were None")])

    #expect(Set(titles) == ["War and Peace", "Peace Talks"])
  }

  @Test func aSlipAndAWordStillBeingTypedCount() async {
    #expect(await shown("intersteller", [hit("Interstellar", .film)]) == ["Interstellar"])
    #expect(await shown("harry pot", [hit("Harry Potter", .film)]) == ["Harry Potter"])
  }

  @Test func wordsTypedTogetherMatchATitleThatSplitsThem() async {
    #expect(await shown("spiderman", [hit("Spider-Man", .film)]) == ["Spider-Man"])
  }

  @Test func theCreatorsNameIsEnough() async {
    let titles = await shown(
      "murakami", [hit("Norwegian Wood", by: "Haruki Murakami"), hit("Norwegian Wood")])

    #expect(titles == ["Norwegian Wood"])
    #expect(
      await shown("dune frank herbert", [hit("Dune", by: "Frank Herbert")]) == ["Dune"])
  }

  /// A film found by its French name ("Le Parrain") shows under its English one.
  @Test func anotherNameTheSourceKnowsIsEnough() async {
    let titles = await shown(
      "le parrain", [hit("The Godfather", .film, alsoKnownAs: ["Le Parrain", "Der Pate"])])

    #expect(titles == ["The Godfather"])
  }

  /// Open Library lists "War and Peace" under "Война и мир": it can't be compared, so it stays.
  @Test func aTitleInAnotherAlphabetIsShown() async {
    #expect(await shown("war and peace", [hit("Война и мир")]) == ["Война и мир"])
  }

  /// "it" is all small words: they count then.
  @Test func aTitleOfOnlySmallWordsStillMatches() async {
    #expect(await shown("it", [hit("It", by: "Stephen King"), hit("Carrie")]) == ["It"])
  }

  /// Two letters swapped is one slip, in short words too.
  @Test func swappedLettersAreOneSlip() async {
    #expect(await shown("the godfahter", [hit("The Godfather", .film)]) == ["The Godfather"])
    #expect(await shown("dnue", [hit("Dune")]) == ["Dune"])
  }

  @Test func lettersWrittenTwoWaysAreTheSame() async {
    #expect(await shown("coeur", [hit("Cœur")]) == ["Cœur"])
    #expect(await shown("strasse", [hit("Straße")]) == ["Straße"])
  }

  /// "the office uk series": every word of the title was typed, whatever else was.
  @Test func aTitleTypedWholeAmongOtherWordsIsShown() async {
    #expect(
      await shown("the office uk series", [hit("The Office", .series, by: "The Office")])
        == ["The Office"])
  }

  /// Only the title's alphabet counts: an alias in Cyrillic doesn't keep an unrelated film.
  @Test func anAliasInAnotherAlphabetIsNotEnough() async {
    #expect(
      await shown("inception", [hit("Cooking", .film, alsoKnownAs: ["Кулинария"])]).isEmpty)
  }

  @Test func aMediumWithNothingCloseShowsNothing() async {
    let found = await Lookup(sources: [
      FixedSource(result: .success([hit("Inception", .film)])),
      FixedSource(result: .success([hit("Cooking for Two", .series)])),
    ]).search("inception").candidates

    #expect(found.map(\.mediaType) == [.film])
  }

  @Test func nothingCloseShowsAnEmptyList() async {
    #expect(await shown("qwxz plorb", [hit("Dune"), hit("Emma")]).isEmpty)
  }
}
