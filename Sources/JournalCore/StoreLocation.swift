import Foundation
import SwiftData

/// Where the journal's database lives. Never hard-code a path elsewhere: switching the app and
/// its extensions to a shared App Group must stay a change of this one value.
public enum StoreLocation: Sendable, Equatable {
  /// Nothing touches the disk. For tests and previews.
  case inMemory
  /// The app's own container (v1 default).
  case appContainer
  /// A container shared with the app's extensions and the CLI.
  case appGroup(String)
  /// An explicit file. For tests.
  case file(URL)
}

extension StoreLocation {
  static let storeFileName = "Journal.store"

  /// The Mac store shared by the app and the Safari extension: the team-ID-prefixed App Group
  /// the running bundle was built for (Info.plist `MullAppGroup`, from Config/Signing.xcconfig).
  /// A build without a team has none, and opening it fails with `appGroupUnavailable`.
  public static var macShared: StoreLocation {
    .appGroup(appGroupIdentifier(in: Bundle.main.infoDictionary) ?? "")
  }

  /// The App Group named in an Info.plist, `nil` when the build had no team: the key missing
  /// or empty, its team part blank (".eu…"), or the build setting left unexpanded.
  static func appGroupIdentifier(in info: [String: Any]?) -> String? {
    guard let group = info?["MullAppGroup"] as? String, !group.isEmpty,
      !group.hasPrefix("."), !group.contains("$(")
    else { return nil }
    return group
  }

  /// The CloudKit container a build syncs through (Info.plist `MulliCloudContainer`, from
  /// MULL_ICLOUD in Config/Signing.xcconfig); `nil` when the build has iCloud off.
  public static func iCloudContainer(in info: [String: Any]?) -> String? {
    guard let container = info?["MulliCloudContainer"] as? String,
      container.hasPrefix("iCloud."), !container.contains("$(")
    else { return nil }
    return container
  }

  /// With `iCloudContainer`, the journal syncs through the person's private iCloud database
  /// (the stored models follow the CloudKit rules); without, it stays on the device.
  func configuration(schema: Schema, iCloudContainer: String? = nil) throws -> ModelConfiguration {
    if self == .inMemory {
      return ModelConfiguration(
        UUID().uuidString, schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    }
    let url = try storeURL()
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    return ModelConfiguration(
      schema: schema, url: url,
      cloudKitDatabase: iCloudContainer.map { .private($0) } ?? .none)
  }

  public func storeURL() throws -> URL {
    switch self {
    case .inMemory:
      preconditionFailure("An in-memory store has no URL")
    case .file(let url):
      return url
    case .appContainer:
      // A per-app folder, so an unsandboxed Mac build doesn't write into the shared
      // Application Support root.
      let support = try FileManager.default.url(
        for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
      let folder = Bundle.main.bundleIdentifier ?? "mull"
      return support.appendingPathComponent(folder, isDirectory: true)
        .appendingPathComponent(Self.storeFileName)
    case .appGroup(let identifier):
      guard
        let group = FileManager.default.containerURL(
          forSecurityApplicationGroupIdentifier: identifier)
      else { throw JournalError.appGroupUnavailable(identifier) }
      return group.appendingPathComponent("Library/Application Support", isDirectory: true)
        .appendingPathComponent(Self.storeFileName)
    }
  }
}
