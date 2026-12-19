import JournalCore
import SwiftUI

/// "youtube.com ↗": opens the article, video or episode itself.
struct EntryLink: View {
  let url: URL
  let site: String

  var body: some View {
    Link(destination: url) {
      HStack(spacing: 4) {
        Text(verbatim: site)
        Image(systemName: "arrow.up.right").font(Theme.icon(9, .semibold))
      }
    }
    .buttonStyle(.plain)
    .font(Theme.sans(13)).foregroundStyle(Theme.gold)
  }
}

/// "View in Apple Podcasts ↗" next to a cover from Apple (their artwork terms), "View on
/// TVmaze ↗" or "View on Open Library ↗" for theirs (a link back), "View on Wikimedia Commons ↗"
/// for a Commons file (its page names the author and licence). Small and quiet; plain text
/// until the store page is known.
struct CoverCreditLink: View {
  let credit: CoverCredit

  private var title: String {
    switch credit.source {
    case .appleTV: String(localized: "View in Apple TV")
    case .applePodcasts: String(localized: "View in Apple Podcasts")
    case .appleBooks: String(localized: "View in Apple Books")
    case .tvmaze: String(localized: "View on TVmaze")
    case .wikimediaCommons: String(localized: "View on Wikimedia Commons")
    case .openLibrary: String(localized: "View on Open Library")
    case .youtube: String(localized: "View on YouTube")
    }
  }

  var body: some View {
    Group {
      if let url = credit.url {
        Link(destination: url) {
          HStack(spacing: 4) {
            Text(title)
            Image(systemName: "arrow.up.right").font(Theme.icon(9, .semibold))
          }
        }
        .buttonStyle(.plain)
      } else {
        Text(title)
      }
    }
    .font(Theme.sans(12))
    .foregroundStyle(Theme.muted)
  }
}
