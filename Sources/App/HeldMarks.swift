import Foundation
import JournalCore

/// What a slot's card shows of its entry's reflection: the gold frame and the stars.
struct SlotMarks: Equatable {
  var hasTakeaway: Bool
  var rating: Int?
}

extension SlotMarks {
  init(_ slot: CollectionOverview.Slot) {
    self.init(hasTakeaway: slot.hasTakeaway, rating: slot.rating)
  }
}

/// Keeps a slot's marks as they were while its pane is open, so the card doesn't change under
/// the pane with every word typed; they show once the pane closes or another slot is chosen.
struct HeldMarks {
  private var held: [UUID: SlotMarks] = [:]

  /// Freezes a slot's marks as they are now. Holding it again keeps the first.
  mutating func hold(_ id: UUID, _ marks: SlotMarks) {
    if held[id] == nil { held[id] = marks }
  }

  /// What the card shows: the held marks while held, else the slot's own.
  func marks(of id: UUID, now: SlotMarks) -> SlotMarks {
    held[id] ?? now
  }

  /// Lets go of every slot but `open`; returns those whose marks changed while held, to show
  /// them with a little emphasis.
  mutating func release(keeping open: UUID?, now: [UUID: SlotMarks]) -> Set<UUID> {
    var changed = Set<UUID>()
    for (id, marks) in held where id != open {
      if let current = now[id], current != marks { changed.insert(id) }
      held[id] = nil
    }
    return changed
  }
}
