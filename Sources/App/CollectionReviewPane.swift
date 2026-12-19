import JournalCore
import SwiftUI

/// A finished collection's own review: a rating, takeaways and a few lines about it as a
/// whole. Saved as typed. Opened from the wall's header once every slot is logged.
struct CollectionReviewPane: View {
  let journal: Journal
  let wall: CollectionOverview
  let close: () -> Void

  @State private var rating: Int?
  @State private var takeaways: [Takeaway]
  @State private var text: String
  @State private var errorMessage: String?
  /// Started when the pane opens (the collection is finished then): a refresh adding a slot
  /// while typing doesn't stop the saving.
  @State private var session: ReviewSession?
  @Environment(\.horizontalSizeClass) private var sizeClass

  private struct Takeaway: Identifiable, Equatable {
    let id = UUID()
    var text: String
  }

  init(journal: Journal, wall: CollectionOverview, close: @escaping () -> Void) {
    self.journal = journal
    self.wall = wall
    self.close = close
    let review = wall.review ?? CollectionReview()
    _rating = State(initialValue: review.rating)
    _takeaways = State(initialValue: review.takeaways.map { Takeaway(text: $0) })
    _text = State(initialValue: review.text)
    _session = State(initialValue: try? journal.startReview(of: wall.id))
  }

  private var isCompact: Bool { sizeClass == .compact }
  private var inset: CGFloat { isCompact ? 22 : 36 }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        HStack(alignment: .top) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Your review").font(Theme.sans(13)).foregroundStyle(Theme.muted)
            Text(wall.title).font(Theme.sans(isCompact ? 22 : 28, .bold))
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer()
          CloseButton(action: close)
        }
        RatingPicker(rating: $rating)
        VStack(alignment: .leading, spacing: 0) {
          Text("Takeaways").font(Theme.sans(13, .semibold)).foregroundStyle(Theme.muted)
            .padding(.bottom, 8)
          ForEach($takeaways) { $takeaway in
            LineField(
              prompt: String(localized: "What stays with you from all of it?"),
              text: $takeaway.text,
              removal: RemovalRule.removal(
                for: ReflectionField(kind: .takeaway, answer: takeaway.text))
            ) {
              takeaways.removeAll { $0.id == takeaway.id }
            }
          }
          Button {
            takeaways.append(Takeaway(text: ""))
          } label: {
            Label("Add a takeaway", systemImage: "plus").font(Theme.sans(13))
              .foregroundStyle(Theme.muted).padding(.vertical, 6).contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
        VStack(alignment: .leading, spacing: 8) {
          Text("Review").font(Theme.sans(13, .semibold)).foregroundStyle(Theme.muted)
          TextField("How was it, all of it?", text: $text, axis: .vertical)
            .textFieldStyle(.plain).font(Theme.sans(16)).lineLimit(4...)
            .padding(.vertical, 12)
            .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        }
        if let errorMessage {
          Text(errorMessage).font(Theme.note).foregroundStyle(Theme.gold)
        }
      }
      .padding(.horizontal, inset).padding(.vertical, isCompact ? 24 : 38)
    }
    .foregroundStyle(Theme.ink)
    .onChange(of: rating) { save() }
    .onChange(of: takeaways) { save() }
    .onChange(of: text) { save() }
  }

  private func save() {
    do {
      let review = CollectionReview(
        rating: rating, takeaways: takeaways.map(\.text), text: text)
      if let session {
        try journal.saveReview(review, in: session)
      } else {
        try journal.saveReview(review, of: wall.id)
      }
      errorMessage = nil
    } catch {
      errorMessage = String(localized: "That couldn't be saved. Please try again.")
    }
  }
}
