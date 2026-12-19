#if os(macOS)
  import AppKit
  import SafariServices
  import SwiftUI

  /// Settings' Safari extension section: whether Safari has mull's extension turned on, and a
  /// button that opens Safari's settings on it. Safari is asked again each time mull comes to
  /// the front, so turning it on there shows here on return.
  struct SafariExtensionSection: View {
    /// On, off or unknown; nil until Safari is first asked.
    @State private var state: SafariExtensionSetting.State?
    /// Set when Safari's settings couldn't be opened.
    @State private var openMessage: LocalizedStringResource?
    private let extensionID = SafariExtensionSetting.extensionID(
      appID: Bundle.main.bundleIdentifier ?? "")
    private let showsUnsignedHint = SafariExtensionSetting.needsUnsignedHint()

    var body: some View {
      Section {
        HStack {
          Text("Log what you read from Safari's toolbar.")
          Spacer()
          if let state {
            Text(state.text).foregroundStyle(.secondary)
          }
        }
        Button("Open in Safari") { Task { await openInSafari() } }
          .buttonStyle(.plain).foregroundStyle(Theme.gold)
        if let openMessage {
          Text(openMessage).font(Theme.note).foregroundStyle(.secondary)
        }
        if showsUnsignedHint {
          Text(
            "Development build: Safari needs Settings > Developer > “Allow unsigned extensions”, which it turns off each time it quits."
          )
          .font(Theme.note).foregroundStyle(.secondary)
        }
      } header: {
        Text("Safari extension")
      }
      .task { await refresh() }
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
      ) {
        _ in
        Task { await refresh() }
      }
    }

    private func refresh() async {
      let answer = try? await SFSafariExtensionManager.stateOfSafariExtension(
        withIdentifier: extensionID)
      state = SafariExtensionSetting.State(isEnabled: answer?.isEnabled)
    }

    private func openInSafari() async {
      var failure: (any Error)?
      do {
        try await SFSafariApplication.showPreferencesForExtension(withIdentifier: extensionID)
      } catch {
        failure = error
      }
      openMessage = SafariExtensionSetting.openMessage(error: failure)
    }
  }
#endif
