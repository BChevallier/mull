import JournalCore
import SwiftUI

/// What the Export menu can do. Every export writes into a folder the user picks.
enum ExportAction { case obsidian, markdown, backup, restore }

/// The export items, shared by the Mac Export menu and the iPhone header menu.
struct ExportMenuItems: View {
  @Binding var pending: ExportAction?

  var body: some View {
    Button("Obsidian vault…") { pending = .obsidian }
    Button("Markdown folder (Notion, Logseq…)…") { pending = .markdown }
    Divider()
    Button("Backup…") { pending = .backup }
    Button("Restore backup…") { pending = .restore }
  }
}

/// One Export menu: Obsidian vault, Markdown folder (Notion, Logseq…), Backup, and
/// restoring a backup.
struct ExportButton: View {
  let journal: Journal
  @State private var pending: ExportAction?
  @State private var message: String?

  var body: some View {
    HStack(spacing: 10) {
      if let message {
        Text(message).font(Theme.sans(12)).foregroundStyle(Theme.faint)
      }
      Menu {
        ExportMenuItems(pending: $pending)
      } label: {
        Text("Export").font(Theme.sans(13)).foregroundStyle(Theme.muted)
      }
      .menuStyle(.button).buttonStyle(.plain).fixedSize()
    }
    .modifier(ExportRunner(journal: journal, pending: $pending, message: $message))
  }
}

/// iPhone: the header has room for the tabs only, so Templates, Export, Settings and
/// Clear Cache sit behind one "…" button.
struct HeaderMenu: View {
  let journal: Journal
  let showTemplates: () -> Void
  @State private var pending: ExportAction?
  @State private var message: String?
  @State private var showsSettings = false

  var body: some View {
    Menu {
      Button("Templates", action: showTemplates)
      Menu("Export") { ExportMenuItems(pending: $pending) }
      Button("Settings") { showsSettings = true }
      Button("Clear Cache") { Task { await clearCoverCache(journal) } }
    } label: {
      Image(systemName: "ellipsis").font(Theme.icon(16, .semibold))
        .foregroundStyle(Theme.muted)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .accessibilityLabel(Text("More"))
    .modifier(ExportRunner(journal: journal, pending: $pending, message: $message))
    .alert(
      message ?? "",
      isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    ) {
      Button("OK") { message = nil }
    }
    .sheet(isPresented: $showsSettings) {
      NavigationStack {
        SettingsView(journal: journal)
          .navigationTitle(Text("Settings"))
          .toolbar {
            ToolbarItem(placement: .confirmationAction) {
              Button("Done") { showsSettings = false }
            }
          }
      }
      .preferredColorScheme(.dark)
    }
  }
}

/// Asks for the folder (or the backup file) and runs the export, leaving a short message.
struct ExportRunner: ViewModifier {
  let journal: Journal
  @Binding var pending: ExportAction?
  @Binding var message: String?

  func body(content: Content) -> some View {
    content.fileImporter(
      isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
      allowedContentTypes: pending == .restore ? [.json] : [.folder]
    ) { result in
      let action = pending
      pending = nil
      guard case .success(let url) = result, let action else { return }
      let access = url.startAccessingSecurityScopedResource()
      defer { if access { url.stopAccessingSecurityScopedResource() } }
      do {
        message = try run(action, at: url)
      } catch JournalError.backupFromMull1 {
        message = String(localized: "This backup is from mull 1. mull 2 starts fresh.")
      } catch {
        message = String(localized: "That didn't work. Please try again.")
      }
    }
  }

  private func run(_ action: ExportAction, at url: URL) throws -> String {
    let stamp = Date().formatted(.iso8601.year().month().day())
    switch action {
    case .obsidian:
      let changes = try VaultWriter.export(try journal.exportVault(), to: url)
      LastVault.remember(url)  // so the Shortcuts "Export vault" action can reuse it
      return String(localized: "Exported, \(changes.count) notes updated")
    case .markdown:
      let folder = url.appendingPathComponent("mull \(stamp)")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let files = try journal.exportMarkdown()
      for file in files {
        try file.contents.write(
          to: folder.appendingPathComponent(file.path), atomically: true, encoding: .utf8)
      }
      return String(localized: "\(files.count) notes exported")
    case .backup:
      try journal.backupData().write(
        to: url.appendingPathComponent("mull backup \(stamp).json"))
      return String(localized: "Backup saved")
    case .restore:
      let summary = try journal.restore(from: Data(contentsOf: url))
      return String(localized: "Restored: \(summary.added) added, \(summary.updated) updated")
    }
  }
}
