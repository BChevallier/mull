/// What the add field's keys do. Its rows: the Collect offer first, the hits (0 and up), then
/// "Add '<text>'" (`nil`) last.
enum AddFieldKeys {
  /// The highlight's value for the Collect row.
  static let offerRow = -1

  /// The row ↓ (`step` 1) or ↑ (-1) highlights next, wrapping round. A highlight on a row
  /// that's gone counts as "Add".
  static func highlight(after highlighted: Int?, by step: Int, hasOffer: Bool, hitCount: Int)
    -> Int?
  {
    let rows: [Int?] = (hasOffer ? [offerRow] : []) + Array(0..<hitCount) + [nil]
    let current = rows.firstIndex { $0 == highlighted } ?? rows.count - 1
    return rows[(current + step + rows.count) % rows.count]
  }

  enum ReturnAction: Equatable {
    case nothing
    case collect
    /// The hit at this index: logged, or added to the wall's collection.
    case pick(Int)
    /// Logs exactly what's typed.
    case addTyped
  }

  /// What Return does. `answered`: the hits are the answer for what's typed now (before that
  /// it does nothing, keeping the text: the meant hit may be coming; offline, the failed
  /// sources answer at once, so "Add" still works). On a wall only a hit goes in.
  static func returnAction(
    highlighted: Int?, hasOffer: Bool, hitCount: Int, answered: Bool, inCollection: Bool
  ) -> ReturnAction {
    guard answered else { return .nothing }
    let hit = highlighted.flatMap { (0..<hitCount).contains($0) ? $0 : nil }
    if inCollection { return hit.map(ReturnAction.pick) ?? .nothing }
    if highlighted == offerRow, hasOffer { return .collect }
    return hit.map(ReturnAction.pick) ?? .addTyped
  }
}
