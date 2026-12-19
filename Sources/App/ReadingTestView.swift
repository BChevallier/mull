import JournalCore
import SwiftUI

/// Times a short passage and checks it was read with one question. The result replaces the
/// journal's reading speed only when accepted.
struct ReadingTestView: View {
  let journal: Journal
  let close: () -> Void

  private enum Step {
    case intro
    case reading(started: Date)
    case question(seconds: Double)
    case result(ReadingTestResult)
  }

  @State private var step = Step.intro
  @State private var passage = ReadingTest.passages.randomElement() ?? ReadingTest.passage

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      switch step {
      case .intro:
        Text("Measure your reading speed").font(Theme.serif(28))
        Text(
          "Read a short passage at your normal pace, as you would read a book. Press Done when you finish, then answer one question about it."
        )
        .foregroundStyle(Theme.muted)
        Text("Right now mull counts \(currentSpeed) words per minute.")
          .font(Theme.sans(13)).foregroundStyle(Theme.faint)
        actions {
          Button("Cancel", action: close).buttonStyle(.plain).foregroundStyle(Theme.muted)
          Button("Start") { step = .reading(started: Date()) }.buttonStyle(GoldButtonStyle())
        }
      case .reading(let started):
        Text(passage.title).font(Theme.sans(18, .bold))
        ScrollView {
          VStack(alignment: .leading, spacing: 14) {
            Text(passage.text).font(Theme.serif(19)).lineSpacing(6)
            if let source = passage.source {
              // The passage stays in English; the credit is shown as written.
              Text(verbatim: source).font(Theme.sans(12)).foregroundStyle(Theme.faint)
            }
          }
          .frame(maxWidth: 620, alignment: .leading)
        }
        actions {
          Button("Done") { step = .question(seconds: Date().timeIntervalSince(started)) }
            .buttonStyle(GoldButtonStyle())
        }
      case .question(let seconds):
        Text(passage.question).font(Theme.sans(18, .semibold))
        ForEach(Array(passage.choices.enumerated()), id: \.offset) { index, choice in
          Button {
            step = .result(
              ReadingTest.score(
                words: passage.wordCount, seconds: seconds,
                answeredCorrectly: index == passage.correctChoice))
          } label: {
            Text(choice).frame(maxWidth: .infinity, alignment: .leading)
              .padding(12)
              .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10))
          }
          .buttonStyle(.plain)
        }
        Button {
          step = .result(
            ReadingTest.score(words: passage.wordCount, seconds: seconds, answeredCorrectly: nil))
        } label: {
          Text("I don't know").foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line))
        }
        .buttonStyle(.plain)
      case .result(let result):
        resultView(result)
      }
    }
    #if os(macOS)
      .padding(32)
      .frame(width: 680)
    #else
      // iPhone: the screen's width, whatever it is.
      .padding(20)
      .frame(maxWidth: .infinity, alignment: .leading)
    #endif
    .frame(minHeight: 360)
    .background(Theme.surface)
    .foregroundStyle(Theme.ink)
    .preferredColorScheme(.dark)
  }

  @ViewBuilder
  private func resultView(_ result: ReadingTestResult) -> some View {
    switch result {
    case .speed(let speed):
      Text("\(speed) words per minute").font(Theme.sans(34, .bold))
      Text("The average adult reads about \(ReadingTest.averageText) words per minute.")
        .foregroundStyle(Theme.muted)
      Text("Using it recalculates the hours of every book and article you haven't timed yourself.")
        .font(Theme.sans(13)).foregroundStyle(Theme.faint)
      actions {
        Button("Try again", action: retry).buttonStyle(.plain).foregroundStyle(Theme.muted)
        Button("Use \(speed) wpm") {
          try? journal.setReadingSpeed(speed)
          close()
        }
        .buttonStyle(GoldButtonStyle())
      }
    case .wrongAnswer:
      Text("Not quite").font(Theme.sans(24, .bold))
      Text(
        "That answer doesn't match the passage, so the time may come from skimming. Try the other passage at your normal pace."
      )
      .foregroundStyle(Theme.muted)
      actions {
        Button("Cancel", action: close).buttonStyle(.plain).foregroundStyle(Theme.muted)
        Button("Try again", action: retry).buttonStyle(GoldButtonStyle())
      }
    case .unsure:
      Text("No speed this time").font(Theme.sans(24, .bold))
      Text(
        "Without the answer the time can't be checked. Try the other passage, reading as you'd read a book."
      )
      .foregroundStyle(Theme.muted)
      actions {
        Button("Cancel", action: close).buttonStyle(.plain).foregroundStyle(Theme.muted)
        Button("Try again", action: retry).buttonStyle(GoldButtonStyle())
      }
    case .implausible:
      Text("That pace looks off").font(Theme.sans(24, .bold))
      Text(
        "The time was outside a normal reading pace. Read at the speed you'd read a book, then press Done."
      )
      .foregroundStyle(Theme.muted)
      actions {
        Button("Cancel", action: close).buttonStyle(.plain).foregroundStyle(Theme.muted)
        Button("Try again", action: retry).buttonStyle(GoldButtonStyle())
      }
    }
  }

  private var currentSpeed: Int {
    (try? journal.readingSpeed()) ?? ReadingTime.averageWordsPerMinute
  }

  private func retry() {
    passage = ReadingTest.next(after: passage)
    step = .intro
  }

  private func actions<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    HStack(spacing: 16) {
      Spacer()
      content()
    }
    .padding(.top, 8)
  }
}

/// "238 words per minute · Test my speed", with the number editable (double-click).
struct ReadingSpeedRow: View {
  let journal: Journal
  @State private var testing = false

  var body: some View {
    HStack(spacing: 8) {
      EditableText(
        value: String(
          localized:
            "\((try? journal.readingSpeed()) ?? ReadingTime.averageWordsPerMinute) words per minute"
        ),
        placeholder: "", font: Theme.sans(13)
      ) { text in
        if let speed = ReadingTest.speed(typed: text) { try? journal.setReadingSpeed(speed) }
      }
      Button("Test my speed") { testing = true }
        .buttonStyle(.plain).font(Theme.sans(13)).foregroundStyle(Theme.gold)
    }
    .sheet(isPresented: $testing) {
      ReadingTestView(journal: journal) { testing = false }
    }
  }
}

extension ReadingTest {
  static var averageText: Int { ReadingTime.averageWordsPerMinute }
}
