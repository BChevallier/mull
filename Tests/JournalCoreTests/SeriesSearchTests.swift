import Foundation
import Testing

@testable import JournalCore

/// Series from TVmaze's show search (recorded 30 Nov 2026 for "the office").
@Suite struct TVmazeSeriesSourceTests {
  @Test func bothOfficesComeBackWithYearNetworkAndEpisodeLength() async throws {
    let source = TVmazeSeriesSource(transport: FakeTransport(try fixture("tvmaze-the-office")))

    let hits = try await source.search("the office")

    let us = try #require(hits.first)
    #expect(us.title == "The Office")
    #expect(us.creator == "The Office")
    #expect(us.mediaType == .series)
    #expect(us.year == 2005)
    #expect(us.network == "NBC")
    #expect(us.durationMinutes == 30)
    #expect(us.externalID == "tvmaze:526")
    #expect(us.sourceURL?.absoluteString == "https://www.tvmaze.com/shows/526/the-office")
    #expect(us.coverURL?.host() == "static.tvmaze.com")
    #expect(hits[1].year == 2001)
    #expect(hits[1].network == "BBC Two")
    #expect(hits.count <= 6)
  }

  @Test func theRequestAsksForShows() async throws {
    let transport = FakeTransport(Data("[]".utf8))
    _ = try await TVmazeSeriesSource(transport: transport).search("Severance")

    let url = try #require(transport.requested.first)
    #expect(url.absoluteString == "https://api.tvmaze.com/search/shows?q=Severance")
  }
}
