import JournalCore
import SwiftUI

/// A collection's own questions ("What would I steal?"), asked when one of its titles is
/// logged. Saved as typed, like everything else.
struct CollectionQuestionsSheet: View {
  let journal: Journal
  let wall: CollectionOverview
  let close: () -> Void

  @State private var questions: [Question]
  @State private var errorMessage: String?
  @Environment(\.horizontalSizeClass) private var sizeClass

  private struct Question: Identifiable, Equatable {
    let id = UUID()
    var text: String
  }

  init(journal: Journal, wall: CollectionOverview, close: @escaping () -> Void) {
    self.journal = journal
    self.wall = wall
    self.close = close
    let kept = wall.questions.map { Question(text: $0) }
    _questions = State(initialValue: kept.isEmpty ? [Question(text: "")] : kept)
  }

  private var inset: CGFloat { sizeClass == .compact ? 22 : 32 }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Questions").font(Theme.sans(13)).foregroundStyle(Theme.muted)
          Text(wall.title).font(Theme.sans(24, .bold))
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer()
        CloseButton(action: close)
      }
      Text("Asked each time you log one of its titles, after your usual ones.")
        .font(Theme.note).foregroundStyle(Theme.muted)
      VStack(alignment: .leading, spacing: 0) {
        ForEach($questions) { $question in
          LineField(
            prompt: String(localized: "What would you like to ask yourself?"),
            text: $question.text,
            removal: RemovalRule.removal(for: ReflectionField(kind: .custom, answer: question.text))
          ) {
            questions.removeAll { $0.id == question.id }
          }
        }
        Button {
          questions.append(Question(text: ""))
        } label: {
          Label("Add a question", systemImage: "plus").font(Theme.sans(13))
            .foregroundStyle(Theme.muted).padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
      if let errorMessage {
        Text(errorMessage).font(Theme.note).foregroundStyle(Theme.gold)
      }
      Spacer(minLength: 0)
    }
    .padding(inset)
    .frame(
      minWidth: sizeClass == .compact ? nil : 460, minHeight: sizeClass == .compact ? nil : 360
    )
    .background(Theme.surface).foregroundStyle(Theme.ink)
    .onChange(of: questions) {
      do {
        try journal.setQuestions(questions.map(\.text), of: wall.id)
        errorMessage = nil
      } catch {
        errorMessage = String(localized: "That couldn't be saved. Please try again.")
      }
    }
  }
}
