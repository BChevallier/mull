import Foundation
import Testing

@testable import JournalCore

/// How names and titles compare, the same everywhere: in search (the same book from two
/// sources), in collections (an author's works, an entry lighting a slot).
@Suite struct TextMatchTests {
  @Test func aSurnameIsTheLastWordBesidesJrAndSr() {
    #expect(TextMatch.surname(of: "Martin Luther King Jr.") == "king")
    #expect(TextMatch.surname(of: "Fyodor Dostoevsky") == "dostoevsky")
    #expect(TextMatch.surname(of: "  ") == nil)
  }

  /// Long surnames are spelt differently between sources; short ones must match exactly.
  @Test func aNameIsThePersonsWhenOneOfItsWordsIsTheSurname() {
    #expect(TextMatch.names("Fyodor Dostoyevsky", surname: "dostoevsky"))
    #expect(TextMatch.names("Mario Puzo & Francis Ford Coppola", surname: "coppola"))
    #expect(TextMatch.names("STEFAN ZWEIG", surname: "zweig"))
    #expect(!TextMatch.names("Stephen Kind", surname: "king"))
    #expect(!TextMatch.names("Kingsley Amis", surname: "king"))
    #expect(!TextMatch.names("Фёдор Достоевский", surname: "dostoevsky"))
  }

  /// One slip from five letters ("Gorky", "Gorki"); a particle written together ("Le Guin",
  /// "LeGuin"); but never a different short name ("King", "Ring").
  @Test func shortSurnamesAllowASlipOrAParticleButNotAnotherName() {
    #expect(TextMatch.names("Maxim Gorki", surname: "gorky"))
    #expect(TextMatch.names("Ursula K. LeGuin", surname: "guin"))
    #expect(TextMatch.names("Daphne DuMaurier", surname: "maurier"))
    #expect(!TextMatch.names("Stephen Ring", surname: "king"))
    #expect(!TextMatch.names("Gwen Ifill", surname: "ill"))
  }

  /// Letters changed, added or removed, counted the same for words (search) and title keys
  /// (collections).
  @Test func editDistanceCountsLettersChangedAddedOrRemoved() {
    #expect(TextMatch.editDistance("", "") == 0)
    #expect(TextMatch.editDistance("", "abc") == 3)
    #expect(TextMatch.editDistance("abc", "") == 3)
    #expect(TextMatch.editDistance("kitten", "sitting") == 3)
    #expect(TextMatch.editDistance("punishement", "punishment") == 1)
    #expect(TextMatch.editDistance("dostoevsky", "dostoievski") == 2)
    #expect(TextMatch.editDistance("flaw", "lawn") == 2)
    #expect(TextMatch.editDistance("café", "cafe") == 1)
  }

  /// A title key is near a typed one when at most one letter per eight differs; shorter ones
  /// must match.
  @Test func aTitleKeyIsNearWithOneSlipPerEightLetters() {
    #expect(TitleKey.isNear("keepers of the lost cities", "keeper of the lost cities"))
    #expect(!TitleKey.isNear("lost cities", "keepers of the lost cities"))
    #expect(TitleKey.isNear("dune", "dune"))
    #expect(!TitleKey.isNear("dune", "done"))
    #expect(TitleKey.isNear("mistborns", "mistborn"))
    #expect(!TitleKey.isNear("mistbxrns", "mistborn"))
    #expect(TitleKey.isNear("the well of ascension", "the well of asension"))
  }

  @Test func textIsLatinWhenEveryLetterIs() {
    #expect("Rêves d'Œdipe, 2".isLatin)
    #expect(!"Война и мир".isLatin)
    #expect(!"ポートレイト".isLatin)
  }
}
