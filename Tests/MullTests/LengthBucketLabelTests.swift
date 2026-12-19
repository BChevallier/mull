import Testing

@testable import Mull

/// Stats › Length: each bucket's label, from the media's thresholds (books 200/400/700 pages,
/// podcasts 30/60/121 min, films 90/120/150 min, videos 10/30/60 min).
@Suite struct LengthBucketLabelTests {
  @Test func booksCountPages() {
    #expect(LengthBucketLabel.text(from: 0, to: 200, inPages: true) == "< 200 pages")
    #expect(LengthBucketLabel.text(from: 200, to: 400, inPages: true) == "200–399 pages")
    #expect(LengthBucketLabel.text(from: 400, to: 700, inPages: true) == "400–699 pages")
    #expect(LengthBucketLabel.text(from: 700, to: nil, inPages: true) == "≥ 700 pages")
  }

  @Test func podcastsEndOverTwoHours() {
    #expect(LengthBucketLabel.text(from: 0, to: 30, inPages: false) == "under 30 min")
    #expect(LengthBucketLabel.text(from: 30, to: 60, inPages: false) == "30–59 min")
    #expect(LengthBucketLabel.text(from: 60, to: 121, inPages: false) == "1 h–2 h")
    // The last bucket starts at 121 min so that exactly 2 h stays in the one before.
    #expect(LengthBucketLabel.text(from: 121, to: nil, inPages: false) == "over 2 h")
  }

  @Test func filmsShowHoursAndMinutes() {
    #expect(LengthBucketLabel.text(from: 0, to: 90, inPages: false) == "under 1 h 30")
    #expect(LengthBucketLabel.text(from: 90, to: 120, inPages: false) == "1 h 30–1 h 59")
    #expect(LengthBucketLabel.text(from: 120, to: 150, inPages: false) == "2 h–2 h 29")
    #expect(LengthBucketLabel.text(from: 150, to: nil, inPages: false) == "2 h 30 or more")
  }

  @Test func videosEndAtAnHourOrMore() {
    #expect(LengthBucketLabel.text(from: 10, to: 30, inPages: false) == "10–29 min")
    #expect(LengthBucketLabel.text(from: 60, to: nil, inPages: false) == "1 h or more")
  }
}
