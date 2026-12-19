import XCTest

/// A scripted walk through the iPhone app that saves a screenshot (and the accessibility tree)
/// after every step, for checking by eye: `scripts/ui-tour.sh`. Not part of check.sh.
/// It runs against whatever journal the simulator has, so it never asserts on content.
final class UITour: XCTestCase {
  private var app: XCUIApplication!
  private var step = 0
  private let folder = URL(
    filePath: ProcessInfo.processInfo.environment["TOUR_DIR"] ?? NSTemporaryDirectory())

  override func setUp() {
    continueAfterFailure = true
    app = XCUIApplication()
    // Past the first-launch price screen, which would cover every step.
    app.launchArguments += ["-mull.seenPriceScreen", "YES"]
    app.launch()
  }

  private func shot(_ name: String) {
    step += 1
    let base = folder.appending(path: String(format: "%02d-%@", step, name))
    try? XCUIScreen.main.screenshot().pngRepresentation.write(
      to: base.appendingPathExtension("png"))
    try? app.debugDescription.write(
      to: base.appendingPathExtension("txt"), atomically: true, encoding: .utf8)
    print("TOUR \(base.path()).png")
  }

  private func tap(_ element: XCUIElement, _ name: String, wait: Double = 3) {
    if element.waitForExistence(timeout: wait), element.isHittable {
      element.tap()
    } else {
      print("TOUR MISSING \(name)")
    }
  }

  /// Types only when something has keyboard focus, so one missing field doesn't end the tour.
  private func type(_ text: String) {
    if app.keyboards.count > 0 { app.typeText(text) } else { print("TOUR NO KEYBOARD for \(text)") }
  }

  func testTour() {
    shot("library")
    tap(app.buttons["Open a random entry"], "dice")
    sleep(1)
    shot("dice-entry")
    app.swipeDown(velocity: .fast)
    sleep(1)
    tap(app.descendants(matching: .any)["Search your library"].firstMatch, "library search (top)")
    sleep(1)
    shot("library-search-open")
    type("Tesla")
    sleep(1)
    shot("library-search-typed")
    tap(app.buttons["Clear search"], "clear search")
    app.tap()
    app.swipeUp()
    shot("library-scrolled")
    app.swipeDown()

    // Open the first card.
    let card = app.buttons.matching(
      NSPredicate(format: "label CONTAINS[c] 'h' OR label CONTAINS 'min'")
    ).element(boundBy: 0)
    tap(card, "first card")
    sleep(1)
    shot("pane")
    let empty = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Write a line…'"))
    let visible = empty.allElementsBoundByIndex.first { $0.isHittable }
    tap(visible ?? empty.firstMatch, "empty pane field")
    sleep(1)
    type("Typed on the tour")
    shot("pane-typing")
    app.swipeUp()
    shot("pane-scrolled")
    app.swipeDown(velocity: .fast)
    app.swipeDown(velocity: .fast)
    sleep(1)
    shot("pane-dismissed")

    // The add field with a search.
    tap(app.textFields["What did you just finish?"], "add field")
    type("Schachnovelle Zweig")
    sleep(4)
    shot("search-results")
    type("\n")
    sleep(2)
    shot("after-return")
    app.swipeDown(velocity: .fast)
    sleep(1)

    // The … menu and what's behind it.
    tap(app.buttons["More"], "more menu")
    sleep(1)
    shot("more-menu")
    tap(app.buttons["Templates"], "templates")
    sleep(1)
    shot("templates")
    app.swipeDown(velocity: .fast)
    sleep(1)
    tap(app.buttons["More"], "more menu")
    tap(app.buttons["Settings"], "settings")
    sleep(1)
    shot("settings")
    app.swipeDown(velocity: .fast)
    sleep(1)

    // Collections, and a wall ("Want to" is always there).
    tap(app.buttons["Collections"], "collections tab")
    sleep(1)
    shot("collections")
    tap(app.staticTexts["Want to"].firstMatch, "want to")
    sleep(1)
    shot("wall")
    tap(app.buttons["Collections"].firstMatch, "back to collections")
    sleep(1)

    // Voices.
    tap(app.buttons["Voices"], "voices tab")
    sleep(1)
    shot("people")
    tap(
      app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'entr'")).element(boundBy: 0),
      "person")
    sleep(1)
    shot("person")
    app.swipeDown(velocity: .fast)
    sleep(1)

    // Stats.
    tap(app.buttons["Stats"], "stats tab")
    sleep(1)
    shot("stats")
    app.swipeUp()
    shot("stats-scrolled")
    app.swipeUp()
    shot("stats-bottom")

    // Library search.
    tap(app.buttons["Library"], "library tab")
    tap(app.descendants(matching: .any)["Search your library"].firstMatch, "library search")
    sleep(1)
    type("Acquired")
    sleep(1)
    shot("library-search")
  }

  /// Real searches typed into the add field, one screenshot of the results each: what a
  /// person actually sees (`scripts/ui-tour.sh --search`). Nothing is logged. Same queries as
  /// `LiveSearchTests`, which checks the expected hit is among them.
  func testSearchTour() {
    let queries = [
      "schachnovelle zweig", "acquired tesla", "a few good men", "12 angry men", "breaking bad",
      "doctor who", "shadow & bone",
    ]
    tap(app.textFields["What did you just finish?"], "add field")
    for query in queries {
      type(query)
      sleep(5)  // the search waits for a pause in typing, then asks every source
      shot("search-" + query.replacingOccurrences(of: " ", with: "-"))
      type(String(repeating: XCUIKeyboardKey.delete.rawValue, count: query.count))
    }
  }
}
