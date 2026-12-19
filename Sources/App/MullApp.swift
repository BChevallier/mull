import Foundation
import JournalCore
import SwiftUI

@main
struct MullApp: App {
  @State private var journal = SharedJournal.journal

  init() {
    LaunchCheck.start()
    // Covers are loaded from the web; keep them around so the shelf doesn't refetch every time.
    URLCache.shared = URLCache(memoryCapacity: 50_000_000, diskCapacity: 300_000_000)
    Theme.registerFonts()
    // Never in tests: they'd write into the real App Group.
    if !Self.isTestHost { AppLanguage.shareWithPopover() }
  }

  /// Tests run inside the app (as its test host), so they must never open the real journal.
  /// On a Mac the journal lives in the App Group, shared with the Safari extension.
  static var isTestHost: Bool {
    ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
  }

  /// The build's CloudKit container when iCloud is on (MULL_ICLOUD); never in tests or the
  /// launch check.
  static var iCloudContainer: String? {
    guard !isTestHost, !LaunchCheck.isOn else { return nil }
    return StoreLocation.iCloudContainer(in: Bundle.main.infoDictionary)
  }

  static var storeLocation: StoreLocation {
    if isTestHost { return .inMemory }
    if LaunchCheck.isOn { return LaunchCheck.store }
    #if os(macOS)
      return .macShared
    #else
      return .appContainer
    #endif
  }

  var body: some Scene {
    WindowGroup {
      switch journal {
      case .success(let journal):
        WindowRoot(journal: journal)
      case .failure(let error):
        ContentUnavailableView(
          "Your journal couldn't be opened",
          systemImage: "exclamationmark.triangle",
          description: Text(error.localizedDescription))
      }
    }
    .defaultSize(width: 1280, height: 820)
    .commands {
      ZoomCommands()
      CacheCommands(journal: try? journal.get())
    }
    #if os(macOS)
      .windowStyle(.hiddenTitleBar)
    #endif
    #if os(macOS)
      Settings { SettingsView(journal: try? journal.get()) }
    #endif
  }
}

/// One window. Its content is rebuilt at a new zoom so every size picks up the factor; where
/// the window is and what it's collecting live here, so they stay. Each window has its own.
struct WindowRoot: View {
  let journal: Journal
  @AppStorage(Zoom.key) private var zoom = 1.0
  @State private var navigation = Navigation()
  @State private var collector: Collector
  @AppStorage(PriceScreen.seenKey) private var seenPrice = false
  @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColour

  init(journal: Journal) {
    self.journal = journal
    _collector = State(initialValue: Collector(journal: journal))
  }

  var body: some View {
    ContentView(journal: journal, navigation: navigation, collector: collector).id(zoom)
      .environment(\.marksLitWithoutColour, differentiateWithoutColour)
      .dynamicTypeSize(...Theme.largestText)
      .sheet(isPresented: showsPrice) {
        PriceScreen { seenPrice = true }
          .interactiveDismissDisabled()
          #if os(iOS)
            .presentationDetents([.medium, .large])
          #endif
      }
  }

  /// The price screen, once per device while the beta lasts.
  private var showsPrice: Binding<Bool> {
    Binding(get: { PriceScreen.shows(seen: seenPrice) }, set: { if !$0 { seenPrice = true } })
  }
}
