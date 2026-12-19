import SwiftUI
import Testing

@testable import Mull

/// Tags wrap onto new lines instead of squeezing (which broke "aerospace" into "aerosp/ace").
@Suite struct FlowLayoutTests {
  @Test func itemsWrapWhenTheLineIsFull() {
    let rows = FlowLayout.rows(
      for: [
        CGSize(width: 60, height: 20), CGSize(width: 60, height: 20), CGSize(width: 60, height: 20),
      ],
      width: 140, spacing: 6)
    #expect(rows == [[0, 1], [2]])
  }

  @Test func anItemWiderThanTheLineGetsItsOwnLine() {
    let rows = FlowLayout.rows(
      for: [
        CGSize(width: 30, height: 20), CGSize(width: 300, height: 20),
        CGSize(width: 30, height: 20),
      ],
      width: 140, spacing: 6)
    #expect(rows == [[0], [1], [2]])
  }

  @Test func everythingOnOneLineWhenItFits() {
    let rows = FlowLayout.rows(
      for: [CGSize(width: 40, height: 20), CGSize(width: 40, height: 20)], width: 140, spacing: 6)
    #expect(rows == [[0, 1]])
  }
}
