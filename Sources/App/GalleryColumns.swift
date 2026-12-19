import CoreGraphics

/// Cards per Library row: as many as fit at their narrowest (a cover and a readable title),
/// two to five; four in a usual Mac window, three with the pane open. On iPhone: two, one
/// when zoomed. (Fixed counts broke when the pane narrowed the gallery: cards overlapped.)
enum GalleryColumns {
  static func count(for width: CGFloat, isCompact: Bool, zoom: CGFloat = Zoom.current) -> Int {
    // A zoomed iPhone (Display Zoom, 320 pt) has no room for a cover and a title twice.
    if isCompact { return width < 360 ? 1 : 2 }
    let spacing: CGFloat = 14
    let usable = width - 2 * 40  // the page's side padding
    let fitting = Int((usable + spacing) / (230 * zoom + spacing))
    return min(5, max(2, fitting))
  }
}
