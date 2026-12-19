import Testing

@testable import Mull

/// The add field's keys. Rows run: the Collect offer (if any), the hits, then "Add '<text>'"
/// (`nil`) last; ↑ and ↓ wrap round.
@Suite struct AddFieldKeysTests {
  private let offer = AddFieldKeys.offerRow

  @Test func downGoesFromAddRoundToTheOfferThenTheHits() {
    func down(_ from: Int?) -> Int? {
      AddFieldKeys.highlight(after: from, by: 1, hasOffer: true, hitCount: 2)
    }
    #expect(down(nil) == offer)
    #expect(down(offer) == 0)
    #expect(down(0) == 1)
    #expect(down(1) == nil)
  }

  @Test func upGoesBackFromAddToTheLastHit() {
    func up(_ from: Int?) -> Int? {
      AddFieldKeys.highlight(after: from, by: -1, hasOffer: true, hitCount: 2)
    }
    #expect(up(nil) == 1)
    #expect(up(0) == offer)
    #expect(up(offer) == nil)
  }

  @Test func withoutAnOfferTheHitsComeFirst() {
    #expect(AddFieldKeys.highlight(after: nil, by: 1, hasOffer: false, hitCount: 2) == 0)
    #expect(AddFieldKeys.highlight(after: 0, by: -1, hasOffer: false, hitCount: 2) == nil)
    #expect(AddFieldKeys.highlight(after: nil, by: 1, hasOffer: false, hitCount: 0) == nil)
  }

  /// A highlight on a hit that's gone counts as "Add", the last row.
  @Test func aHighlightThatIsGoneStartsFromAdd() {
    #expect(AddFieldKeys.highlight(after: 5, by: 1, hasOffer: false, hitCount: 2) == 0)
    #expect(AddFieldKeys.highlight(after: offer, by: 1, hasOffer: false, hitCount: 2) == 0)
  }

  /// Return before any answer for what's typed keeps the text: the meant hit may be coming.
  @Test func returnWaitsForTheAnswer() {
    #expect(
      AddFieldKeys.returnAction(
        highlighted: 0, hasOffer: false, hitCount: 2, answered: false, inCollection: false)
        == .nothing)
  }

  @Test func returnInTheJournalTakesTheHighlightedRow() {
    func action(_ highlighted: Int?, hasOffer: Bool = true) -> AddFieldKeys.ReturnAction {
      AddFieldKeys.returnAction(
        highlighted: highlighted, hasOffer: hasOffer, hitCount: 2, answered: true,
        inCollection: false)
    }
    #expect(action(offer) == .collect)
    #expect(action(1) == .pick(1))
    #expect(action(nil) == .addTyped)
    #expect(action(offer, hasOffer: false) == .addTyped)
    #expect(action(2) == .addTyped)
  }

  /// On a wall, Return only adds a highlighted hit; never the typed text.
  @Test func returnOnAWallAddsOnlyAHit() {
    func action(_ highlighted: Int?) -> AddFieldKeys.ReturnAction {
      AddFieldKeys.returnAction(
        highlighted: highlighted, hasOffer: false, hitCount: 2, answered: true,
        inCollection: true)
    }
    #expect(action(0) == .pick(0))
    #expect(action(nil) == .nothing)
    #expect(action(2) == .nothing)
  }
}
