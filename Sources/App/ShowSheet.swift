import JournalCore
import SwiftUI

/// After picking a show (a podcast or a series) in search: "Collect" on top, then its episodes
/// (a series' from TVmaze, starting at the one after the last logged). One episode per entry;
/// picking one logs it. Nothing forces picking an episode.
struct ShowSheet: View {
  let journal: Journal
  let show: Candidate
  /// Fixed episodes for renders and tests; `nil` asks TVmaze.
  var load: (() async throws -> TVShowEpisodes)? = nil
  /// Fixed podcast episodes for renders and tests; `nil` asks Apple.
  var loadPodcast: (() async throws -> PodcastShowEpisodes)? = nil
  /// Collects the whole show as a collection; `nil` hides the row.
  var collect: ((CollectionOffer) -> Void)? = nil
  let logged: (LoggedItem) -> Void
  let cancel: () -> Void

  @State private var list: TVShowEpisodes?
  @State private var podcastList: PodcastShowEpisodes?
  @State private var failed = false
  /// The season chosen above the episode list; `nil` until one is, which opens on the next
  /// episode's (`TVShowEpisodes.openingSeason`).
  @State private var season: Int?

  init(
    journal: Journal, show: Candidate, episodes: [TVEpisode]? = nil,
    podcastEpisodes: PodcastShowEpisodes? = nil,
    load: (() async throws -> TVShowEpisodes)? = nil,
    loadPodcast: (() async throws -> PodcastShowEpisodes)? = nil,
    collect: ((CollectionOffer) -> Void)? = nil, logged: @escaping (LoggedItem) -> Void,
    cancel: @escaping () -> Void
  ) {
    self.journal = journal
    self.show = show
    self.collect = collect
    self.load = load
    self.loadPodcast = loadPodcast
    self.logged = logged
    self.cancel = cancel
    _list = State(initialValue: episodes.map { TVShowEpisodes(hasEnded: false, episodes: $0) })
    _podcastList = State(initialValue: podcastEpisodes)
  }

  private var isPodcast: Bool { show.isPodcastShow }
  private var isLoaded: Bool { isPodcast ? podcastList != nil : list != nil }
  @Environment(\.horizontalSizeClass) private var sizeClass

  private var next: TVEpisode? {
    list.flatMap { try? journal.nextEpisode(ofShow: show.title, in: $0.episodes) }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .firstTextBaseline) {
        Text(show.title).font(Theme.sans(17, .bold)).foregroundStyle(Theme.ink)
        Spacer()
        Button("Cancel", action: cancel).buttonStyle(.plain)
          .font(Theme.sans(13)).foregroundStyle(Theme.muted)
      }
      .padding(18)
      collectRow
      if isPodcast { podcastContent } else { content }
    }
    .frame(width: sizeClass == .compact ? nil : 380, height: sizeClass == .compact ? nil : 460)
    .background(Theme.surface)
    .task { if !isLoaded { await fetch() } }
  }

  @ViewBuilder
  private var content: some View {
    if let list, !list.episodes.isEmpty {
      let shown = season ?? list.openingSeason(next: next)
      seasonPicker(list, shown: shown)
      ScrollViewReader { scroller in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            if let next {
              Button {
                log(next)
              } label: {
                VStack(alignment: .leading, spacing: 2) {
                  Text("Next: \(next.place.display)").font(Theme.sans(12, .semibold))
                    .foregroundStyle(Theme.colour(for: .series))
                  Text(next.name).font(Theme.sans(15, .semibold)).foregroundStyle(Theme.ink)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .padding(.horizontal, 18).padding(.bottom, 8)
            }
            ForEach(list.seasons.first { $0.number == shown }?.episodes ?? []) { episode in
              row(episode).id(episode.place)
            }
          }
          .padding(.bottom, 18)
        }
        .onAppear { if let next { scroller.scrollTo(next.place, anchor: .center) } }
        .onChange(of: season) {
          if let first = list.seasons.first(where: { $0.number == shown })?.episodes.first {
            scroller.scrollTo(first.place, anchor: .top)
          }
        }
      }
    } else if failed || list != nil {
      VStack(alignment: .leading, spacing: 12) {
        Text("The episode list couldn't be loaded.")
          .font(Theme.sans(14)).foregroundStyle(Theme.muted)
        Button("Add an episode by hand") {
          if let item = try? journal.logItem(title: show.title, mediaType: .series) {
            logged(item)
          }
        }
        .buttonStyle(.plain).font(Theme.sans(14, .semibold)).foregroundStyle(Theme.gold)
      }
      .padding(18)
      Spacer(minLength: 0)
    } else {
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  /// "Season 1 2 3 …": one season's episodes at a time. Scrolls sideways for long shows.
  private func seasonPicker(_ list: TVShowEpisodes, shown: Int?) -> some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 6) {
        Text("Season").font(Theme.sans(12, .semibold)).foregroundStyle(Theme.muted)
          .padding(.trailing, 4)
        ForEach(list.seasons, id: \.number) { item in
          let isOn = item.number == shown
          Button {
            season = item.number
          } label: {
            Text(verbatim: "\(item.number)")
              .font(Theme.sans(13, isOn ? .semibold : .regular)).monospacedDigit()
              .frame(minWidth: 18)
              .padding(.horizontal, 10).padding(.vertical, 5)
              .foregroundStyle(isOn ? Theme.background : Theme.muted)
              .background(isOn ? Theme.ink : .clear, in: Capsule())
              .overlay(Capsule().strokeBorder(isOn ? .clear : Theme.line))
              .contentShape(Capsule())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(Text("Season \(item.number)"))
          .accessibilityAddTraits(isOn ? .isSelected : [])
        }
      }
      .padding(.horizontal, 18).padding(.vertical, 8)
    }
  }

  /// "Collect": every episode of the show as a collection, on the Collections tab.
  @ViewBuilder
  private var collectRow: some View {
    if let collect, let offer = CollectionOffer(show: show) {
      Button {
        collect(offer)
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text("Collect").font(Theme.sans(15, .semibold)).foregroundStyle(Theme.gold)
          Text("Every episode of \(show.title)").font(Theme.sans(12)).foregroundStyle(Theme.muted)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .padding(.horizontal, 18).padding(.bottom, 8)
    }
  }

  private var podcastNext: PodcastEpisode? {
    podcastList.flatMap { try? journal.nextPodcastEpisode(of: show.title, in: $0.episodes) }
  }

  @ViewBuilder
  private var podcastContent: some View {
    if let podcastList, !podcastList.episodes.isEmpty {
      let next = podcastNext
      ScrollViewReader { scroller in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            if let next {
              Button {
                logPodcast(next)
              } label: {
                VStack(alignment: .leading, spacing: 2) {
                  Text("Next").font(Theme.sans(12, .semibold))
                    .foregroundStyle(Theme.colour(for: .podcastEpisode))
                  Text(next.title).font(Theme.sans(15, .semibold)).foregroundStyle(Theme.ink)
                    .lineLimit(2)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .padding(.horizontal, 18).padding(.bottom, 8)
            }
            Text("Episodes").font(Theme.sans(12, .semibold)).foregroundStyle(Theme.muted)
              .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 4)
            ForEach(podcastList.episodes) { episode in
              podcastRow(episode, isNext: episode == next).id(episode.id)
            }
          }
          .padding(.bottom, 18)
        }
        .onAppear { if let next { scroller.scrollTo(next.id, anchor: .center) } }
      }
    } else if failed || podcastList != nil {
      Text("The episode list couldn't be loaded.")
        .font(Theme.sans(14)).foregroundStyle(Theme.muted).padding(18)
      Spacer(minLength: 0)
    } else {
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private func podcastRow(_ episode: PodcastEpisode, isNext: Bool) -> some View {
    Button {
      logPodcast(episode)
    } label: {
      HStack(spacing: 10) {
        Text(episode.title).font(Theme.sans(14)).foregroundStyle(Theme.ink).lineLimit(1)
        Spacer(minLength: 0)
        if let minutes = episode.durationMinutes {
          Text(Theme.duration(minutes)).font(Theme.sans(12))
            .foregroundStyle(Theme.muted).monospacedDigit()
        }
      }
      .padding(.horizontal, 18).frame(minHeight: 40)
      .background(isNext ? Theme.raised.opacity(0.6) : .clear)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  private func logPodcast(_ episode: PodcastEpisode) {
    if let item = try? journal.logPodcastEpisode(episode, of: show) { logged(item) }
  }

  private func row(_ episode: TVEpisode) -> some View {
    Button {
      log(episode)
    } label: {
      HStack(spacing: 10) {
        Text(verbatim: "E\(episode.place.episode)").font(Theme.sans(13, .semibold))
          .foregroundStyle(Theme.muted).monospacedDigit().frame(width: 34, alignment: .leading)
        Text(episode.name).font(Theme.sans(14)).foregroundStyle(Theme.ink).lineLimit(1)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 18).frame(minHeight: 40)
      .background(episode == next ? Theme.raised.opacity(0.6) : .clear)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  private func fetch() async {
    do {
      if isPodcast {
        if let loadPodcast {
          podcastList = try await loadPodcast()
        } else if let id = show.externalID, let cached = PodcastEpisodeCache.shared[id] {
          podcastList = cached
        } else {
          let list = try await ITunesPodcastSource().episodes(of: show)
          if let id = show.externalID { PodcastEpisodeCache.shared[id] = list }
          podcastList = list
        }
      } else if let load {
        list = try await load()
      } else if let showID = show.externalID {
        list = try await TVmazeSeriesSource().episodes(showID: showID)
      } else {
        list = TVShowEpisodes(hasEnded: false, episodes: [])
      }
    } catch is CancellationError {
      return
    } catch {
      if !Task.isCancelled { failed = true }
    }
  }

  private func log(_ episode: TVEpisode) {
    guard let item = try? journal.logEpisode(episode, of: show) else { return }
    logged(item)
  }
}
