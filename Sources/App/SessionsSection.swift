import JournalCore
import SwiftUI

/// Sessions on an item in progress: what was logged so far, and a row to log the next one.
/// A session is written only when "Log session" is pressed.
struct SessionsSection: View {
  let journal: Journal
  let itemID: UUID
  @State private var label = ""
  @State private var takeaway = ""

  var body: some View {
    let sessions = (try? journal.sessions(of: itemID)) ?? []
    VStack(alignment: .leading, spacing: 0) {
      Text("Sessions").font(Theme.sans(13, .semibold)).foregroundStyle(Theme.muted)
        .padding(.bottom, 8)
      ForEach(sessions) { session in
        SessionRow(session: session) { try? journal.removeSession(session.id) }
      }
      VStack(alignment: .leading, spacing: 8) {
        TextField("Which part? (e.g. ch. 3–4)", text: $label)
          .textFieldStyle(.plain).font(Theme.sans(13, .semibold)).foregroundStyle(Theme.gold)
        TextField("Write a line…", text: $takeaway, axis: .vertical)
          .textFieldStyle(.plain).font(Theme.sans(15)).lineLimit(1...)
        Button("Log session", action: log)
          .buttonStyle(.plain).font(Theme.sans(13, .semibold)).foregroundStyle(Theme.gold)
          .disabled(label.trimmingCharacters(in: .whitespaces).isEmpty)
      }
      .padding(.vertical, 12)
      .overlay(alignment: .top) { Theme.line.frame(height: 1) }
    }
  }

  private func log() {
    guard (try? journal.logSession(on: itemID, label: label, takeaway: takeaway)) != nil else {
      return
    }
    label = ""
    takeaway = ""
  }
}

/// A logged session with its × (hover only; hold when it has a label or a takeaway).
struct SessionRow: View {
  let session: Session
  let remove: () -> Void
  @State private var isHovered = false

  var body: some View {
    HStack(alignment: .top) {
      VStack(alignment: .leading, spacing: 3) {
        Text(
          verbatim:
            "\(session.label) · \(session.date.formatted(date: .abbreviated, time: .omitted))"
        )
        .font(Theme.sans(12, .semibold)).foregroundStyle(Theme.gold)
        Text(session.reflection.fields.first?.answer ?? "").font(Theme.sans(15))
      }
      Spacer(minLength: 8)
      RemoveButton(
        removal: RemovalRule.removal(for: session), isHovered: isHovered, action: remove)
    }
    .padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle())
    .onHover { isHovered = $0 }
    .overlay(alignment: .top) { Theme.line.frame(height: 1) }
  }
}
