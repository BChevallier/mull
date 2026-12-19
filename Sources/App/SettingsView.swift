import JournalCore
import SwiftUI

/// Settings (⌘, on a Mac, a sheet from the header menu on iPhone): language, reading speed,
/// collections' squares, the Safari extension (Mac) and a feedback link.
struct SettingsView: View {
  let journal: Journal?
  @State private var language = AppLanguage.current()
  @AppStorage(OverviewSettings.showsGridKey) private var showsGrid = false
  /// The language mull opened in: a different choice shows the "quit and reopen" note.
  private let openedIn: AppLanguage

  init(journal: Journal?, openedIn: AppLanguage = AppLanguage.openedIn) {
    self.journal = journal
    self.openedIn = openedIn
  }

  var body: some View {
    Form {
      Section {
        Picker("Language", selection: $language) {
          ForEach(AppLanguage.allCases) { Text(verbatim: $0.name).tag($0) }
        }
        if language != openedIn {
          // The language is read once, at launch. mull never quits or reopens itself (App
          // Review): the person does. On a Mac, Quit quits normally.
          HStack {
            Text("Quit and reopen mull to use the new language.")
              .font(Theme.note).foregroundStyle(.secondary)
            #if os(macOS)
              Spacer()
              Button("Quit mull") { NSApp.terminate(nil) }
            #endif
          }
        }
      }
      .listRowBackground(Theme.surface)
      if let journal {
        Section {
          ReadingSpeedRow(journal: journal)
          Text("Books and articles are counted in hours from their pages or words at this speed.")
            .font(Theme.note).foregroundStyle(.secondary)
        } header: {
          Text("Reading speed")
        }
        .listRowBackground(Theme.surface)
      }
      Section {
        Toggle("Show each collection's squares", isOn: $showsGrid)
        Text("One small square per item under each collection, lit once it's logged.")
          .font(Theme.note).foregroundStyle(.secondary)
      } header: {
        Text("Collections")
      }
      .listRowBackground(Theme.surface)
      #if os(macOS)
        SafariExtensionSection()
          .listRowBackground(Theme.surface)
      #endif
      Section {
        if let feedback = Self.feedbackURL {
          Link("Send feedback", destination: feedback)
            .buttonStyle(.plain).foregroundStyle(Theme.gold)
        }
        Link("Privacy policy", destination: SitePage.privacy)
          .buttonStyle(.plain).foregroundStyle(Theme.gold)
        Link("Imprint", destination: SitePage.imprint)
          .buttonStyle(.plain).foregroundStyle(Theme.gold)
        Text("Lookups send only what's needed to find titles, never who you are.")
          .font(Theme.note).foregroundStyle(.secondary)
      }
      .listRowBackground(Theme.surface)
    }
    .formStyle(.grouped)
    // The app's colours, not the system's grey.
    .scrollContentBackground(.hidden)
    .background(Theme.background)
    .tint(Theme.gold)
    #if os(macOS)
      .frame(width: 480)
    #endif
    .onChange(of: language) { language.apply() }
  }

  /// A mail draft to the feedback address with this version and system filled in.
  private static var feedbackURL: URL? {
    let info = Bundle.main.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    let os = ProcessInfo.processInfo.operatingSystemVersion
    #if os(macOS)
      let system = "macOS"
    #else
      let system = "iOS"
    #endif
    return BetaOffer.feedbackURL(
      version: "\(version) (\(build))",
      system: "\(system) \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)")
  }
}

/// mull's public pages (site/, built by scripts/build-site.py, served by GitHub Pages once the
/// repository is public). App Store Connect asks for the privacy policy's address too.
enum SitePage {
  static let privacy = URL(string: "https://bchevallier.github.io/mull/privacy/")!
  static let imprint = URL(string: "https://bchevallier.github.io/mull/imprint/")!
}
