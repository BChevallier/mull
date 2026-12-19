import JournalCore
import SwiftUI

/// "320 pages · 6 h", "4,200 words · 18 min" or "1 h 30": double-click a number to change it.
/// Pages and words recompute the time at the reader's speed; a typed time is kept as typed.
struct LengthLine: View {
  let journal: Journal
  let item: LoggedItem
  @State private var testing = false

  private var speed: Int { (try? journal.readingSpeed()) ?? ReadingTime.averageWordsPerMinute }

  var body: some View {
    HStack(spacing: 6) {
      switch item.mediaType {
      case .book:
        EditableText(
          value: item.pageCount.map { String(localized: "\($0) pages") } ?? "",
          placeholder: String(localized: "Add pages"), font: Theme.sans(13)
        ) { text in
          ignoringErrors { try journal.setPageCount(of: item.id, to: ItemLength.number(in: text)) }
        }
        separator
        Menu {
          Button("Fiction") { ignoringErrors { try journal.setFiction(of: item.id, to: true) } }
          Button("Non-fiction") {
            ignoringErrors { try journal.setFiction(of: item.id, to: false) }
          }
          Button("Unknown") { ignoringErrors { try journal.setFiction(of: item.id, to: nil) } }
        } label: {
          Text(fictionLabel).font(Theme.sans(13))
        }
        .menuStyle(.button).buttonStyle(.plain).fixedSize()
        separator
      case .article:
        EditableText(
          value: item.wordCount.map { String(localized: "\($0.formatted()) words") } ?? "",
          placeholder: String(localized: "Add words"), font: Theme.sans(13)
        ) { text in
          ignoringErrors { try journal.setWordCount(of: item.id, to: ItemLength.number(in: text)) }
        }
        separator
      default:
        EmptyView()
      }
      durationField
      if item.mediaType == .book || item.mediaType == .article {
        Button {
          testing = true
        } label: {
          Image(systemName: "stopwatch").font(Theme.icon(11))
        }
        .buttonStyle(.plain)
        .help(Text("Your reading speed: \(speed) words per minute. Click to measure it."))
        .accessibilityLabel(Text("Measure reading speed"))
      }
      Spacer(minLength: 0)
    }
    .foregroundStyle(Theme.muted)
    .sheet(isPresented: $testing) {
      ReadingTestView(journal: journal) { testing = false }
    }
  }

  /// The length typed by hand (everything but series, whose hours follow from episodes).
  private var durationField: some View {
    EditableText(
      value: item.durationMinutes.map(Theme.duration) ?? "",
      placeholder: String(localized: "Add length"), font: Theme.sans(13)
    ) { text in
      if let minutes = TypedInput.minutes(text) {
        ignoringErrors { try journal.setDuration(of: item.id, minutes: minutes) }
      }
    }
  }

  private var fictionLabel: String {
    switch item.isFiction {
    case true?: String(localized: "Fiction")
    case false?: String(localized: "Non-fiction")
    case nil: String(localized: "Fiction?")
    }
  }

  private var separator: some View {
    Text(verbatim: "·").font(Theme.sans(13))
  }

  /// A length or fiction choice that fails to save is left as it was, without a message.
  private func ignoringErrors(_ action: () throws -> Void) {
    try? action()
  }
}
