import Foundation
import SwiftData
import Testing

@testable import JournalCore

/// iCloud sync is one build setting (MULL_ICLOUD in Config/Signing.xcconfig): on, the build
/// names its CloudKit container in the Info.plist (`MulliCloudContainer`) and the journal syncs
/// through it; off (the default), the key is empty and the journal stays on the device.
@Suite struct ICloudSettingTests {
  @Test func theContainerIsReadFromTheInfoPlist() {
    let info = ["MulliCloudContainer": "iCloud.eu.knightheaven.mull"]
    #expect(StoreLocation.iCloudContainer(in: info) == "iCloud.eu.knightheaven.mull")
  }

  @Test func offOrUnexpandedMeansNoSync() {
    #expect(StoreLocation.iCloudContainer(in: nil) == nil)
    #expect(StoreLocation.iCloudContainer(in: ["MulliCloudContainer": ""]) == nil)
    #expect(
      StoreLocation.iCloudContainer(in: ["MulliCloudContainer": "$(MULL_ICLOUD_CONTAINER)"]) == nil)
    #expect(
      StoreLocation.iCloudContainer(in: ["MulliCloudContainer": "eu.knightheaven.mull"]) == nil)
  }
}

/// Two devices each make their own "Want to" before they first sync: once both arrive, they
/// become one, the oldest, keeping every slot once.
@MainActor
@Suite struct WantToMergeTests {
  private func candidate(_ title: String) -> Candidate {
    Candidate(
      title: title, creator: nil, mediaType: .book, year: nil, coverURL: nil, sourceURL: nil,
      externalID: "test:\(title)")
  }

  @Test func twoWantToFromTwoDevicesBecomeOne() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let mine = try journal.ensureWantTo()
    try journal.addSlot(candidate("Dune"), to: mine)
    try journal.addSlot(candidate("Solaris"), to: mine)
    // The other device's, as sync brings it: made later, with Dune too and Heat.
    clock.advance(by: 60)
    let theirs = CollectionRecord(
      kind: .list, title: "Want to", sourceID: Journal.wantToSourceID, coverURL: nil,
      createdAt: clock.now)
    journal.context.insert(theirs)
    for (order, title) in ["Dune", "Heat"].enumerated() {
      let slot = SlotRecord(
        CollectionSlot(id: "test:\(title)", title: title, mediaType: .book), order: order)
      journal.context.insert(slot)
      slot.collection = theirs
    }
    try journal.context.save()

    let kept = try journal.ensureWantTo()

    #expect(kept == mine)
    #expect(try journal.collections().filter(\.isWantTo).count == 1)
    #expect(try journal.collection(mine)?.slots.map(\.title) == ["Dune", "Solaris", "Heat"])
  }
}
