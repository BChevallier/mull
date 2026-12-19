import CoreText
import JournalCore
import SwiftUI

/// Design tokens (dark only, warm). Views use only these, never raw colours.
/// Source of truth for the look: the "B · Months, vertical" board on the design canvas.
enum Theme {
  static let background = Color(hex: 0x16120E)
  static let surface = Color(hex: 0x201A15)
  static let raised = Color(hex: 0x2A221B)
  static let line = Color(hex: 0x352B22)
  /// A collection slot not yet logged.
  static let unlitSlot = Color.white.opacity(0.08)
  /// How much a slot not yet logged is darkened (its cover also loses its colour).
  static let unlitSlotDimming = 0.55
  /// The writing on a slot's cover follows the card's side, so iPhone cards and zoomed Mac
  /// cards keep its proportion. Sizes are for a card `wallCard` wide at 100% zoom.
  static func slotWriting(_ size: CGFloat, side: CGFloat) -> CGFloat { size * side / 120 }
  private static func slotFont(_ size: CGFloat, _ weight: Font.Weight, side: CGFloat) -> Font {
    .custom("Instrument Sans", size: slotWriting(size, side: side)).weight(weight)
  }
  /// The number or place written on a slot's cover: dimmed, discreet.
  static func slotBadge(side: CGFloat) -> Font {
    slotFont(12, .semibold, side: side).monospacedDigit()
  }
  static let slotBadgeInk = Color.white.opacity(0.7)
  /// The stars written on a slot's cover.
  static func slotStars(side: CGFloat) -> Font { slotFont(13, .regular, side: side) }
  /// The title written on a slot's cover: white once logged, a little dimmer before.
  static func slotTitle(side: CGFloat) -> Font { slotFont(14, .semibold, side: side) }
  static func slotTitleInk(isLit: Bool) -> Color { Color.white.opacity(isLit ? 1 : 0.8) }
  /// The margin around the writing on a slot's cover.
  static var slotInset: CGFloat { size(6) }
  /// The shades behind the writing on a slot's cover: the title's along the bottom, a lighter
  /// one behind the number at the top.
  static let slotTitleShade = Color.black.opacity(0.75)
  static let slotBadgeShade = Color.black.opacity(0.38)
  /// A side pane's width (an entry, a voice, a slot).
  static var paneWidth: CGFloat { size(430) }
  /// A slot's square in the Collections overview.
  static var overviewSlot: CGFloat { size(14) }
  /// A collection's cover on its overview card.
  static func overviewCover(isCompact: Bool) -> CGFloat { size(isCompact ? 72 : 92) }
  /// The widest a card's name and bar get on the overview, so the bar stays short on a wide Mac.
  static var overviewCardText: CGFloat { size(380) }
  /// The narrowest an overview column gets: a whole card (cover, gap, name and bar). Two fit in
  /// a wide Mac window, one on iPhone.
  static var overviewColumn: CGFloat { size(490) }
  /// The gold frame round a reviewed collection's cover: thicker on a larger cover.
  static func reviewedFrame(side: CGFloat) -> CGFloat { max(2, side / 36) }
  /// The loading ring at the end of the search field.
  static let loadingRing: CGFloat = 18
  /// A slot's card on a wall: its cover's side on the Mac (iPhone fits three per row).
  static var wallCard: CGFloat { size(120) }
  /// A collection's own cover in its wall's header.
  static func collectionCover(isCompact: Bool) -> CGFloat { size(isCompact ? 88 : 136) }
  /// The space between cards on a wall, across and down.
  static var wallCardSpacing: CGFloat { size(14) }
  /// A card's cover side on a wall this wide: three to a row on iPhone, `wallCard` on the Mac.
  static func wallCardSide(in width: CGFloat, isCompact: Bool) -> CGFloat {
    guard isCompact else { return wallCard }
    return max(1, ((width - 2 * wallCardSpacing) / 3).rounded(.down))
  }
  /// How many cards of `side` fit side by side in `width`.
  static func wallColumns(in width: CGFloat, side: CGFloat) -> Int {
    max(1, Int(((width + wallCardSpacing) / (side + wallCardSpacing)).rounded(.down)))
  }
  static let ink = Color(hex: 0xF1E8DA)
  static let muted = Color(hex: 0xA39684)
  static let faint = Color(hex: 0x6F6457)
  static let gold = Color(hex: 0xE8C07A)
  /// Rating stars on a cover: deeper and solid, with a dark edge under them.
  static let coverStars = Color(hex: 0xF2B544)
  static let coverStarsEdge = Color.black.opacity(0.75)
  static let onGold = Color(hex: 0x16120E)
  /// The veil over cover images: they add warmth without taking over.
  static let veil = Color(hex: 0x16120E).opacity(0.6)
  /// Behind a sheet laid over the screen (iPhone panes).
  static let scrim = Color.black.opacity(0.5)
  /// Mac: the room between the window's title strip and the page's first row (the tabs).
  static let topBarGap: CGFloat = 34
  /// Mac: how far the page scrolls under the title strip before the top bar shows.
  static let topBarThreshold: CGFloat = 4
  /// How far below the title strip the pointer still brings the bar up.
  static let topBarHoverMargin: CGFloat = 12
  /// Mac: the top bar blurs the page passing under it, warmed with the page's own colour and
  /// closed by a hairline.
  static let topBarMaterial = Material.ultraThinMaterial
  static let topBarTint = background.opacity(0.7)
  static let topBarEdge = line
  /// Under a side pane, on the page to its left.
  static let shadow = Color.black.opacity(0.4)
  /// Under the add field's results, lighter than a pane's.
  static let fieldShadow = Color.black.opacity(0.3)
  /// The add field's fill, a shade lighter than the page.
  static let fieldFill = Color.white.opacity(0.04)
  /// A row's title in the add field's results and offers.
  static let rowTitle = Font.body.weight(.medium)
  /// A row's second line, hints and short messages.
  static let note = Font.footnote
  /// The warm lamplight glow in the top-left corner.
  static let glow = RadialGradient(
    colors: [Color(red: 0.94, green: 0.71, blue: 0.39).opacity(0.18), .clear],
    center: UnitPoint(x: 0.1, y: -0.2), startRadius: 0, endRadius: 700)

  /// Text in mull's type, at the zoom (Mac, ⌘+ and ⌘−) and, on iPhone, scaled with the text
  /// size chosen in Settings (relative to body text; the app caps it at `largestText`).
  static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    .custom("Instrument Sans", size: size * Zoom.current, relativeTo: .body).weight(weight)
  }

  static func serif(_ size: CGFloat, italic: Bool = false) -> Font {
    .custom(
      italic ? "InstrumentSerif-Italic" : "InstrumentSerif-Regular", size: size * Zoom.current,
      relativeTo: .title)
  }

  /// The largest text size followed: beyond it the Library's two columns run off an iPhone's
  /// screen (rendered by iphoneLargeText).
  static let largestText = DynamicTypeSize.xxLarge

  /// An SF Symbol's size, beside text or alone on a button.
  static func icon(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    .system(size: size, weight: weight)
  }

  /// A layout size (card height, pane width…) at the current zoom.
  static func size(_ value: CGFloat) -> CGFloat { value * Zoom.current }

  /// A medium's colour: the one chosen in Templates, else its default. Unsorted stays grey.
  @MainActor
  static func colour(for type: MediaType?) -> Color {
    guard let type else { return Color(hex: 0x9C98A6) }
    return colour(hex: MediaColourState.shared.colours[type] ?? MediaColours.defaults[type] ?? 0)
  }

  /// A colour from 0xRRGGBB stored as `Int` (the journal's media colours).
  static func colour(hex: Int) -> Color {
    Color(hex: UInt32(truncatingIfNeeded: hex))
  }

  static func name(for type: MediaType?) -> String {
    switch type {
    case .video: String(localized: "Video")
    case .podcastEpisode: String(localized: "Podcast")
    case .book: String(localized: "Book")
    case .article: String(localized: "Article")
    case .film: String(localized: "Film")
    case .series: String(localized: "Series (one)", defaultValue: "Series", comment: "Singular")
    case nil: String(localized: "Unsorted")
    }
  }

  static func pluralName(for type: MediaType) -> String {
    switch type {
    case .video: String(localized: "Videos")
    case .podcastEpisode: String(localized: "Podcasts")
    case .book: String(localized: "Books")
    case .article: String(localized: "Articles")
    case .film: String(localized: "Films")
    case .series: String(localized: "Series", comment: "Plural")
    }
  }

  static func pluralName(or type: MediaType?) -> String {
    type.map(pluralName(for:)) ?? String(localized: "unsorted items")
  }

  /// "15 min", "2 h 10", "21 h".
  static func duration(_ minutes: Int) -> String {
    if minutes < 60 { return String(localized: "\(minutes) min") }
    let hours = minutes / 60
    let rest = minutes % 60
    if rest == 0 || hours >= 10 { return String(localized: "\(hours) h") }
    return String(localized: "\(hours) h \(String(format: "%02d", rest))")
  }

  static func stars(_ rating: Int) -> String { String(repeating: "★", count: rating) }

  /// Registers the bundled Instrument fonts (OFL). Called once at launch.
  static func registerFonts() {
    let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
    CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
  }
}

extension Color {
  init(hex: UInt32) {
    self.init(
      .sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255)
  }
}

extension View {
  /// The shadow a side pane casts on the page to its left.
  func paneShadow() -> some View { shadow(color: Theme.shadow, radius: 30, x: -10) }

  /// A side pane's surface: its fill and shadow, and a thin edge on the left.
  func paneChrome() -> some View {
    background { Rectangle().fill(Theme.surface).paneShadow().ignoresSafeArea() }
      .overlay(alignment: .leading) { Theme.raised.frame(width: 1).ignoresSafeArea() }
  }
}
