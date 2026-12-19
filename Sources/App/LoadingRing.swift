import SwiftUI

/// A small gold coil around a circle, like a slinky bent into a ring, its ends meeting at the
/// top. While something loads it is erased clockwise from the top until nothing is left, then
/// drawn again in the same order, endlessly. With Reduce Motion it stays whole.
struct LoadingRing: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// One erase-and-redraw, in seconds.
  static let cycle = 1.6

  var body: some View {
    TimelineView(.animation(paused: reduceMotion)) { context in
      let shown =
        reduceMotion
        ? 0...1
        : Self.shown(at: context.date.timeIntervalSinceReferenceDate / Self.cycle)
      Coil()
        .trim(from: shown.lowerBound, to: shown.upperBound)
        .stroke(Theme.gold, style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
    }
    .frame(width: Theme.loadingRing, height: Theme.loadingRing)
    .accessibilityElement()
    .accessibilityLabel(Text("Searching"))
  }

  /// The part of the coil drawn at a point in the cycle (whole cycles repeat): the first half
  /// erases it from the top clockwise, the second draws it back from the top clockwise.
  static func shown(at progress: Double) -> ClosedRange<Double> {
    let phase = progress - progress.rounded(.down)
    return phase < 0.5 ? min(1, phase * 2)...1 : 0...min(1, (phase - 0.5) * 2)
  }

  /// The coil: a point circling a ring many times faster than it goes round, which draws small
  /// loops all the way round. Starts and ends at the top, going clockwise.
  struct Coil: Shape {
    var loops = 16

    func path(in rect: CGRect) -> Path {
      let side = min(rect.width, rect.height) / 2
      let loop = side * 0.3
      let ring = side - loop
      let centre = CGPoint(x: rect.midX, y: rect.midY)
      let steps = loops * 24
      var path = Path()
      for step in 0...steps {
        let angle = Double(step) / Double(steps) * 2 * .pi
        let spin = angle * Double(loops + 1)
        let point = CGPoint(
          x: centre.x + ring * sin(angle) + loop * sin(spin),
          y: centre.y - ring * cos(angle) - loop * cos(spin))
        if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
      }
      return path
    }
  }
}
