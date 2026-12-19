import Foundation
import Testing

@testable import JournalCore

/// One slip in a longer word still matches: "punishement" is "Punishment".
@Suite struct TypoTests {
  private func hit(_ title: String, _ type: MediaType = .book) -> Candidate {
    Candidate(
      title: title, creator: nil, mediaType: type, year: nil, coverURL: nil, sourceURL: nil,
      externalID: "\(type.rawValue):\(title)")
  }

  @Test func oneSlipInALongWordStillMatchesExactly() {
    #expect(Lookup.matchRank("Crime and Punishment", "crime and punishement") == 0)  // extra
    #expect(Lookup.matchRank("Breaking Bad", "breakng bad") == 0)  // missing
    #expect(Lookup.matchRank("Interstellar", "intersteller") == 0)  // wrong
  }

  @Test func shortWordsMustBeExact() {
    #expect(Lookup.matchRank("Done", "dune") == 3)
    #expect(Lookup.matchRank("Dune", "dune") == 0)
  }

  @Test func twoSlipsInOneWordAreTooMany() {
    #expect(Lookup.matchRank("Interstellar", "intrstellr") == 3)
  }

  @Test func theRightlySpelledHitBeatsALooseOneForATypo() async {
    let lookup = Lookup(sources: [
      FixedSource(
        result: .success([hit("Crime and Punishment Notes"), hit("Crime and Punishment")]))
    ])

    let first = await lookup.search("crime and punishement").candidates.first

    #expect(first?.title == "Crime and Punishment")
  }
}

@Suite struct TypoDefaultPickTests {
  @Test func returnStillTakesTheTitleTypedWithASlip() {
    let hits = [
      Candidate(
        title: "Crime and Punishment", creator: "Fyodor Dostoyevsky", mediaType: .book,
        year: nil, coverURL: nil, sourceURL: nil, externalID: "applebooks:1")
    ]

    #expect(Lookup.defaultPick(query: "crime and punishement", candidates: hits) == 0)
    #expect(Lookup.defaultPick(query: "crime and punishement dostoyevsky", candidates: hits) == 0)
    #expect(Lookup.defaultPick(query: "crime", candidates: hits) == nil)  // not the title
  }
}
