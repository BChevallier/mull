import JournalCore
import SwiftUI
import Testing

@testable import Mull

#if os(macOS)
  import AppKit
  import WebKit
#else
  import UIKit
#endif

/// Offscreen renders for checking UI by eye (`scripts/render.sh`).

/// Draws `view` at `size` into `<tmp>/mull-renders/<name>.png`, prints the path as
/// "RENDER <path>" and returns it. On the iOS simulator the view is drawn in a real window of
/// the test host, so it gets iPhone size classes and safe areas.
@MainActor
@discardableResult
func renderPNG<V: View>(_ view: V, size: CGSize, name: String) async throws -> URL {
  Theme.registerFonts()
  let root = view.frame(width: size.width, height: size.height)
    .background(Theme.background).foregroundStyle(Theme.ink).preferredColorScheme(.dark)
  #if os(macOS)
    let host = NSHostingView(rootView: root)
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(300))  // let .task and charts settle
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    let png = rep.representation(using: .png, properties: [:])!
  #else
    let scene = try #require(
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    window.frame = CGRect(origin: .zero, size: size)
    window.rootViewController = UIHostingController(rootView: root)
    window.isHidden = false
    defer { window.isHidden = true }
    window.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(500))  // let .task, sheets and charts settle
    let png = UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
  #endif
  let folder = FileManager.default.temporaryDirectory.appending(path: "mull-renders")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let file = folder.appending(path: "\(name).png")
  try png.write(to: file)
  print("RENDER \(file.path())")
  return file
}

/// An in-memory journal with one entry per medium: rated, in progress, with and without
/// covers, long and short titles. The covers are drawn here (a tall book, a wide video frame),
/// so renders look the same offline; they go into `CoverStore.shared` first, because offscreen
/// views never finish loading a cover by themselves.
@MainActor
func sampleJournal() async throws -> Journal {
  let journal = try Journal(location: .inMemory)
  let rows: [(String, String, MediaType, Int, Int?, Bool, String?)] = [
    (
      "Thinking, Fast and Slow", "Daniel Kahneman", .book, 600, 5, false,
      try sampleCover("book", width: 400, height: 600).absoluteString
    ),
    ("Tesla", "Acquired", .podcastEpisode, 180, 4, false, nil),
    ("Dune: Part Two", "Denis Villeneuve", .film, 166, 4, false, nil),
    (
      "Steve Jobs' 2005 Stanford Commencement Address", "Stanford", .video, 15, nil, true,
      try sampleCover("video", width: 640, height: 360).absoluteString
    ),
    ("How to Do Great Work", "Paul Graham", .article, 46, 3, false, nil),
    // A long single word: must shrink, never break mid-word, on an iPhone card.
    ("Schachnovelle", "Stefan Zweig", .book, 111, 4, false, nil),
  ]
  for (title, creator, type, minutes, rating, inProgress, cover) in rows {
    let item = try journal.logItem(
      Candidate(
        title: title, creator: creator, mediaType: type, year: nil,
        coverURL: cover.flatMap(URL.init(string:)), sourceURL: nil, externalID: title,
        durationMinutes: minutes))
    var reflection = try journal.savedReflection(for: item.id)
    reflection.rating = rating
    reflection.fields[0].answer = "A line worth keeping."
    try journal.saveReflection(reflection, for: item.id)
    if inProgress { try journal.setStatus(item.id, .inProgress) }
  }
  // An episode of a series.
  try journal.logEpisode(sampleEpisodes[4], of: sampleShow)
  // One given-up entry, so cards show "Stopped".
  if let essay = try journal.items().first(where: { $0.title == "How to Do Great Work" }) {
    try journal.setStatus(essay.id, .stopped)
  }
  await CoverStore.shared.prefetch(try journal.items().compactMap(\.coverURL))
  return journal
}

/// Render tests run only from scripts/render.sh, never in check.sh.
let rendersEnabled = ProcessInfo.processInfo.environment["MULL_RENDER"] == "1"

/// A made-up cover: a warm gradient with a light band and a dark disc, saved as a PNG in the
/// temporary folder. Enough shape to judge fitting, cropping and the blurred backdrop.
/// A collection's own cover, in colour and in its header's black and white, ready for a render
/// (offscreen views never finish loading one).
func prefetchCollectionCover(_ url: URL) async {
  await CoverStore.shared.prefetch([url])
  _ = await CoverStore.shared.grey(for: url, longestSide: 360)
}

func sampleCover(_ name: String, width: Int, height: Int) throws -> URL {
  let space = CGColorSpaceCreateDeviceRGB()
  let context = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  let colors = [
    CGColor(red: 0.85, green: 0.55, blue: 0.25, alpha: 1),
    CGColor(red: 0.25, green: 0.2, blue: 0.45, alpha: 1),
  ]
  let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1])!
  context.drawLinearGradient(
    gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
  context.setFillColor(CGColor(red: 0.95, green: 0.92, blue: 0.85, alpha: 1))
  context.fill(CGRect(x: 0, y: height * 2 / 3, width: width, height: height / 8))
  context.setFillColor(CGColor(red: 0.1, green: 0.08, blue: 0.07, alpha: 1))
  let side = min(width, height) / 3
  context.fillEllipse(in: CGRect(x: (width - side) / 2, y: height / 4, width: side, height: side))
  let file = FileManager.default.temporaryDirectory.appending(
    path: "mull-cover-\(name).png")
  #if os(macOS)
    let png = NSBitmapImageRep(cgImage: context.makeImage()!)
      .representation(using: .png, properties: [:])!
  #else
    let png = UIImage(cgImage: context.makeImage()!).pngData()!
  #endif
  try png.write(to: file)
  return file
}

#if os(macOS)
  /// Draws `view` in a window like the app's (hidden title bar, so the page runs up under the
  /// title strip), scrolled `scrolled` points down, into `<tmp>/mull-renders/<name>.png`.
  /// The window buttons are drawn too; prints "RENDER <path>".
  @MainActor
  func renderWindowPNG<V: View>(_ view: V, size: CGSize, scrolled: CGFloat = 0, name: String)
    async throws
  {
    Theme.registerFonts()
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(
      rootView: view.foregroundStyle(Theme.ink).preferredColorScheme(.dark))
    window.orderFront(nil)
    defer { window.close() }
    try await Task.sleep(for: .milliseconds(500))
    if scrolled > 0 {
      // The tallest scroll view: the page's, not a field's or a pane's.
      func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
      let page = try #require(
        all(window.contentView!).compactMap { $0 as? NSScrollView }
          .max { $0.documentView?.frame.height ?? 0 < $1.documentView?.frame.height ?? 0 })
      page.contentView.scroll(to: NSPoint(x: 0, y: scrolled - page.contentInsets.top))
      page.reflectScrolledClipView(page.contentView)
    }
    try await Task.sleep(for: .milliseconds(500))  // the bar fades in
    let frame = try #require(window.contentView?.superview)
    let rep = try #require(frame.bitmapImageRepForCachingDisplay(in: frame.bounds))
    frame.cacheDisplay(in: frame.bounds, to: rep)
    let folder = FileManager.default.temporaryDirectory.appending(path: "mull-renders")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "\(name).png")
    try rep.representation(using: .png, properties: [:])!.write(to: file)
    print("RENDER \(file.path())")
  }

  /// Loads the Safari popover's page in a web view with a fake `browser` object (tabs, i18n
  /// from `_locales/en`, storage, native messaging answering `reply`), then snapshots it.
  /// Script errors are printed as "POPOVER ERROR …".
  @MainActor
  func renderPopover(resources: URL, reply: String, name: String) async throws {
    let messages = try String(
      contentsOf: resources.appending(path: "_locales/en/messages.json"), encoding: .utf8)
    let fake = """
      window.onerror = (m) => webkit.messageHandlers.log.postMessage("POPOVER ERROR " + m);
      window.addEventListener("unhandledrejection", (e) =>
        webkit.messageHandlers.log.postMessage("POPOVER ERROR " + e.reason));
      const messages = \(messages);
      globalThis.browser = {
        i18n: { getMessage: (k, subs) => {
          const m = messages[k]; if (!m) return "";
          let text = m.message;
          for (const [name, p] of Object.entries(m.placeholders || {}))
            text = text.replace("$" + name.toUpperCase() + "$", (subs || [])[Number(p.content.slice(1)) - 1] ?? "");
          return text; } },
        tabs: { query: async () => [{ url: "https://www.youtube.com/watch?v=UF8uR6Z6KLc", title: "YouTube" }] },
        storage: { local: { get: async () => ({}), set: async () => {}, remove: async () => {} } },
        runtime: { sendNativeMessage: async () => (\(reply)) },
      };
      """
    let config = WKWebViewConfiguration()
    config.userContentController.addUserScript(
      WKUserScript(source: fake, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    let logger = PopoverLog()
    config.userContentController.add(logger, name: "log")
    let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 380, height: 560), configuration: config)
    web.loadFileURL(
      resources.appending(path: "popup.html"), allowingReadAccessTo: resources)
    try await Task.sleep(for: .seconds(1.5))
    let image = try await web.takeSnapshot(configuration: nil)
    let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
    let folder = FileManager.default.temporaryDirectory.appending(path: "mull-renders")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "\(name).png")
    try rep.representation(using: .png, properties: [:])!.write(to: file)
    print("RENDER \(file.path())")
  }

  final class PopoverLog: NSObject, WKScriptMessageHandler {
    func userContentController(
      _ controller: WKUserContentController, didReceive message: WKScriptMessage
    ) {
      print("\(message.body)")
    }
  }
#endif

/// The Office, as TVmaze lists it (sample: two seasons of 6 and 8 episodes).
let sampleShow = Candidate(
  title: "The Office", creator: "The Office", mediaType: .series, year: 2005,
  coverURL: URL(string: "https://static.tvmaze.com/uploads/images/sample.jpg"),
  sourceURL: URL(string: "https://www.tvmaze.com/shows/526/the-office"),
  externalID: "tvmaze:526")

let sampleEpisodes: [TVEpisode] = {
  let names = [
    "Pilot", "Diversity Day", "Health Care", "The Alliance", "Basketball", "Hot Girl",
    "The Dundies", "Sexual Harassment", "Office Olympics", "The Fire", "Halloween",
    "The Fight", "The Client", "Performance Review",
  ]
  return names.enumerated().map { index, name in
    TVEpisode(
      id: index + 1,
      place: EpisodePlace(season: index < 6 ? 1 : 2, episode: index < 6 ? index + 1 : index - 5),
      name: name, runtimeMinutes: 22, url: nil)
  }
}()
