import SwiftUI

/// Lays views out left to right and wraps to a new line when the next one doesn't fit, like
/// words in a paragraph. Used for tag chips.
struct FlowLayout: Layout {
  var spacing: CGFloat = 6

  /// Which subviews go on which line, by index.
  static func rows(for sizes: [CGSize], width: CGFloat, spacing: CGFloat) -> [[Int]] {
    var rows: [[Int]] = []
    var current: [Int] = []
    var used: CGFloat = 0
    for (index, size) in sizes.enumerated() {
      let needed = current.isEmpty ? size.width : used + spacing + size.width
      if !current.isEmpty, needed > width {
        rows.append(current)
        current = [index]
        used = size.width
      } else {
        current.append(index)
        used = needed
      }
    }
    if !current.isEmpty { rows.append(current) }
    return rows
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? .infinity
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    let rows = Self.rows(for: sizes, width: width, spacing: spacing)
    var height: CGFloat = 0
    var widest: CGFloat = 0
    for row in rows {
      var rowWidth: CGFloat = 0
      var rowHeight: CGFloat = 0
      for index in row {
        rowWidth += sizes[index].width
        rowHeight = max(rowHeight, sizes[index].height)
      }
      rowWidth += spacing * CGFloat(row.count - 1)
      widest = max(widest, rowWidth)
      height += rowHeight
    }
    height += spacing * CGFloat(max(0, rows.count - 1))
    return CGSize(width: proposal.width ?? widest, height: height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    var y = bounds.minY
    for row in Self.rows(for: sizes, width: bounds.width, spacing: spacing) {
      let height = row.map { sizes[$0].height }.max() ?? 0
      var x = bounds.minX
      for index in row {
        subviews[index].place(
          at: CGPoint(x: x, y: y + (height - sizes[index].height) / 2), anchor: .topLeading,
          proposal: ProposedViewSize(sizes[index]))
        x += sizes[index].width + spacing
      }
      y += height + spacing
    }
  }
}
