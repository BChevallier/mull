import Foundation
import Testing

@testable import Mull

/// Settings › Safari extension: which extension it asks Safari about, what the row says about
/// it, and when it explains "Allow unsigned extensions".
@Suite struct SafariExtensionSettingTests {
  @Test func extensionIDFollowsTheApp() {
    #expect(
      SafariExtensionSetting.extensionID(appID: "eu.knightheaven.mull")
        == "eu.knightheaven.mull.SafariExtension")
    #expect(
      SafariExtensionSetting.extensionID(appID: "eu.bastienchevallier.mull")
        == "eu.bastienchevallier.mull.SafariExtension")
  }

  @Test func appStoreBuildsNeedNoHint() {
    let receipt = URL(fileURLWithPath: "/Applications/Mull.app/Contents/_MASReceipt/receipt")
    #expect(!SafariExtensionSetting.needsUnsignedHint(receipt: receipt) { _ in true })
  }

  @Test func buildsWithoutAReceiptShowTheHint() {
    let receipt = URL(fileURLWithPath: "/tmp/Mull.app/Contents/_MASReceipt/receipt")
    #expect(SafariExtensionSetting.needsUnsignedHint(receipt: receipt) { _ in false })
    #expect(SafariExtensionSetting.needsUnsignedHint(receipt: nil) { _ in true })
  }

  @Test func rowSaysOnOffOrThatSafariDidNotSay() {
    #expect(SafariExtensionSetting.State(isEnabled: true) == .on)
    #expect(SafariExtensionSetting.State(isEnabled: false) == .off)
    #expect(SafariExtensionSetting.State(isEnabled: nil) == .unknown)
    #expect(SafariExtensionSetting.State.on.text == "On")
    #expect(SafariExtensionSetting.State.off.text == "Off")
    #expect(SafariExtensionSetting.State.unknown.text == "Safari didn't say")
  }

  @Test func failingToOpenSafarisSettingsSaysSo() {
    struct Failure: Error {}
    #expect(SafariExtensionSetting.openMessage(error: nil) == nil)
    #expect(
      SafariExtensionSetting.openMessage(error: Failure())
        == "Safari's settings couldn't be opened. Safari > Settings > Extensions.")
  }
}
