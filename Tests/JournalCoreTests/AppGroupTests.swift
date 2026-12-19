import Foundation
import Testing

@testable import JournalCore

/// The Mac App Group comes from the build's team (Info.plist key `MullAppGroup`, filled from
/// Config/Signing.xcconfig), so another team can sign mull without editing code.
@Suite struct AppGroupTests {
  @Test func theGroupIsReadFromTheInfoPlist() {
    let info: [String: Any] = ["MullAppGroup": "ABCDE12345.eu.knightheaven.mull"]

    #expect(StoreLocation.appGroupIdentifier(in: info) == "ABCDE12345.eu.knightheaven.mull")
  }

  @Test func aBuildWithoutATeamHasNoGroup() {
    // No key, an empty one, or a team left blank (".eu…"): the journal must not open in a
    // group that belongs to no team.
    #expect(StoreLocation.appGroupIdentifier(in: nil) == nil)
    #expect(StoreLocation.appGroupIdentifier(in: [:]) == nil)
    #expect(StoreLocation.appGroupIdentifier(in: ["MullAppGroup": ""]) == nil)
    let blankTeam = ["MullAppGroup": ".eu.knightheaven.mull"]
    #expect(StoreLocation.appGroupIdentifier(in: blankTeam) == nil)
  }

  @Test func anUnexpandedBuildSettingIsNoGroup() {
    #expect(StoreLocation.appGroupIdentifier(in: ["MullAppGroup": "$(MULL_APP_GROUP)"]) == nil)
  }
}
