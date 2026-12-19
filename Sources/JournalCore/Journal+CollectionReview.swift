import Foundation

/// A finished collection's own review: how it was as a whole.
public struct CollectionReview: Equatable, Sendable {
  public var rating: Int?
  public var takeaways: [String]
  public var text: String

  public init(rating: Int? = nil, takeaways: [String] = [], text: String = "") {
    self.rating = rating
    self.takeaways = takeaways
    self.text = text
  }

  /// Nothing written: no rating, and only blank takeaways and text.
  public var isEmpty: Bool {
    rating == nil && takeaways.allSatisfy(\.isBlank) && text.isBlank
  }
}

/// A review being written: the collection was finished when the writing began. A background
/// refresh may add a grey slot meanwhile; what's typed still saves.
public struct ReviewSession: Equatable, Sendable {
  public let collectionID: UUID
}

extension Journal {
  /// Starts writing the collection's review. Only a finished collection takes one; a
  /// collection that grew keeps its review until it's finished again.
  public func startReview(of id: UUID) throws -> ReviewSession {
    guard let overview = try collection(id) else { throw JournalError.itemNotFound }
    guard overview.canReview else { throw JournalError.collectionNotFinished }
    return ReviewSession(collectionID: id)
  }

  /// Saves the collection's review as written, if it's finished now.
  public func saveReview(_ review: CollectionReview, of id: UUID) throws {
    try saveReview(review, in: startReview(of: id))
  }

  /// Saves the review as written in a session started while the collection was finished.
  public func saveReview(_ review: CollectionReview, in session: ReviewSession) throws {
    guard let record = try collectionRecord(id: session.collectionID) else {
      throw JournalError.itemNotFound
    }
    if let rating = review.rating, !Reflection.ratingRange.contains(rating) {
      throw JournalError.invalidRating
    }
    record.reviewRating = review.rating
    record.reviewTakeawaysJSON =
      review.takeaways.isEmpty
      ? nil : String(data: try JSONEncoder().encode(review.takeaways), encoding: .utf8)
    record.reviewText = review.text
    try commit()
  }
}

extension CollectionRecord {
  /// What was written; `nil` when nothing was.
  var review: CollectionReview? {
    let takeaways =
      reviewTakeawaysJSON.flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) }
      ?? []
    let review = CollectionReview(rating: reviewRating, takeaways: takeaways, text: reviewText)
    return review.isEmpty ? nil : review
  }
}
