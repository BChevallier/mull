import Testing

@testable import Mull

/// Cards per Library row: as many 230 pt cards (14 pt apart, 40 pt page padding each side) as
/// fit, two to five; on iPhone two, one on a zoomed 320 pt screen.
@Suite struct GalleryColumnsTests {
  @Test func iPhoneShowsTwoOrOneWhenZoomed() {
    #expect(GalleryColumns.count(for: 320, isCompact: true) == 1)
    #expect(GalleryColumns.count(for: 359, isCompact: true) == 1)
    #expect(GalleryColumns.count(for: 360, isCompact: true) == 2)
    #expect(GalleryColumns.count(for: 402, isCompact: true) == 2)
  }

  @Test func macFitsAsManyCardsAsTheWidthHolds() {
    // Three cards need 80 + 3 × 230 + 2 × 14 = 798 pt; four 1,042; five 1,286.
    #expect(GalleryColumns.count(for: 797, isCompact: false, zoom: 1) == 2)
    #expect(GalleryColumns.count(for: 798, isCompact: false, zoom: 1) == 3)
    #expect(GalleryColumns.count(for: 1_041, isCompact: false, zoom: 1) == 3)
    #expect(GalleryColumns.count(for: 1_042, isCompact: false, zoom: 1) == 4)
    #expect(GalleryColumns.count(for: 1_286, isCompact: false, zoom: 1) == 5)
  }

  @Test func macKeepsBetweenTwoAndFive() {
    #expect(GalleryColumns.count(for: 300, isCompact: false, zoom: 1) == 2)
    #expect(GalleryColumns.count(for: 3_000, isCompact: false, zoom: 1) == 5)
  }

  @Test func zoomingInMakesCardsWider() {
    // At 2× a card is 460 pt: three need 80 + 1,380 + 28 = 1,488 pt.
    #expect(GalleryColumns.count(for: 1_042, isCompact: false, zoom: 2) == 2)
    #expect(GalleryColumns.count(for: 1_488, isCompact: false, zoom: 2) == 3)
  }
}
