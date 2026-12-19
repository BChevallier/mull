import Charts
import JournalCore
import SwiftUI

/// Stats: hours per medium (pie), hours per month (stacked bars) and a few quiet numbers.
/// Clicking a slice or a legend entry focuses that medium and shows it in detail.
struct StatsView: View {
  let journal: Journal
  /// Opens a creator in People.
  let openPerson: (String) -> Void
  @State private var period: StatsPeriod = .thisYear
  @State private var focus: MediaType?
  @Environment(\.horizontalSizeClass) private var sizeClass

  private var isCompact: Bool { sizeClass == .compact }

  init(journal: Journal, initialFocus: MediaType? = nil, openPerson: @escaping (String) -> Void) {
    self.journal = journal
    self.openPerson = openPerson
    _focus = State(initialValue: initialFocus)
  }

  var body: some View {
    let stats = try? journal.stats(period: period, mediaType: focus)
    VStack(alignment: .leading, spacing: 22) {
      if isCompact {
        VStack(alignment: .leading, spacing: 12) {
          Text("Where your time went").font(Theme.serif(28))
          periodPicker
        }
      } else {
        HStack(alignment: .firstTextBaseline) {
          Text("Where your time went").font(Theme.serif(32))
          Spacer()
          periodPicker
        }
      }
      if let stats, stats.entryCount > 0 {
        summary(stats)
        if isCompact {
          // iPhone: the pie and the rating spread side by side, the rest underneath.
          HStack(alignment: .center, spacing: 18) {
            pie(stats, size: 150)
            if !stats.ratingCounts.isEmpty { ratingSpread(stats) }
          }
          legend(stats)
          reflectionRate(stats)
        } else {
          HStack(alignment: .top, spacing: 36) {
            pie(stats, size: 220)
            legend(stats)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 16) {
              reflectionRate(stats)
              if !stats.ratingCounts.isEmpty { ratingSpread(stats) }
            }
          }
        }
        monthBars(stats)
        if let breakdown = stats.breakdown {
          MediumDetail(breakdown: breakdown, openPerson: openPerson) { focus = nil }
        }
      } else {
        VStack(alignment: .leading, spacing: 6) {
          Text("Nothing to count yet.").font(Theme.sans(18, .semibold))
          Text("Stats appear as you add what you watch, hear and read.")
            .foregroundStyle(Theme.muted)
        }
        .padding(.top, 20)
      }
    }
  }

  // MARK: Parts

  @ViewBuilder private var periodPicker: some View {
    // iPhone: wraps onto a second line when the names don't fit (French, German, narrow
    // screens). Mac: one row, pushed to the right of the title.
    if isCompact {
      FlowLayout(spacing: 8) { periodChips }
    } else {
      HStack(spacing: 8) { periodChips }
    }
  }

  private var periodChips: some View {
    ForEach(StatsPeriod.allCases, id: \.self) { value in
      ChoiceChip(title: Text(Self.name(value)), isOn: period == value) { period = value }
    }
  }

  private func summary(_ stats: Stats) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 14) {
      Text(Theme.duration(stats.totalMinutes)).font(Theme.sans(isCompact ? 34 : 40, .bold))
        .fixedSize()
      Text(PeopleView.entries(stats.entryCount)).font(Theme.sans(15))
        .foregroundStyle(Theme.muted)
      if stats.entriesWithoutLength > 0 {
        Text("\(stats.entriesWithoutLength) without a length").font(Theme.sans(13))
          .foregroundStyle(Theme.faint)
      }
    }
  }

  private func slices(_ stats: Stats) -> [(type: MediaType, minutes: Int)] {
    MediaType.ordered.compactMap { type in
      stats.minutesByMedia[type].flatMap { $0 > 0 ? (type, $0) : nil }
    }
  }

  private func pie(_ stats: Stats, size: CGFloat) -> some View {
    let slices = slices(stats)
    return Chart(slices, id: \.type) { slice in
      SectorMark(
        angle: .value("Minutes", slice.minutes), innerRadius: .ratio(0.58),
        angularInset: 1.5
      )
      .cornerRadius(3)
      .foregroundStyle(Theme.colour(for: slice.type))
      .opacity(focus == nil || focus == slice.type ? 1 : 0.25)
    }
    // Clicks only: hovering does nothing. A click on a slice toggles that medium.
    .chartOverlay { _ in
      GeometryReader { geometry in
        Color.clear.contentShape(Rectangle())
          .onTapGesture { location in
            if let type = PieHit.medium(
              at: location, in: geometry.size, innerRatio: 0.58,
              slices: slices.map { ($0.type, $0.minutes) })
            {
              toggle(type)
            }
          }
      }
    }
    .chartBackground { _ in
      VStack(spacing: 2) {
        Text(focus.map { Theme.pluralName(for: $0) } ?? String(localized: "All media"))
          .font(Theme.sans(12)).foregroundStyle(Theme.muted)
        Text(Theme.duration(focus.flatMap { stats.minutesByMedia[$0] } ?? stats.totalMinutes))
          .font(Theme.sans(18, .bold))
      }
    }
    .frame(width: Theme.size(size), height: Theme.size(size))
  }

  private func legend(_ stats: Stats) -> some View {
    let total = max(1, stats.minutesByMedia.values.reduce(0, +))
    return VStack(alignment: .leading, spacing: 10) {
      ForEach(MediaType.ordered, id: \.self) { type in
        let minutes = stats.minutesByMedia[type] ?? 0
        Button {
          toggle(type)
        } label: {
          HStack(spacing: 10) {
            Circle().fill(Theme.colour(for: type)).frame(width: 9, height: 9)
            Text(Theme.pluralName(for: type)).font(Theme.sans(14, focus == type ? .bold : .regular))
            Spacer(minLength: 12)
            Text(Theme.duration(minutes)).font(Theme.sans(14)).monospacedDigit()
            Text(Percent.text(Double(minutes) / Double(total)))
              .font(Theme.sans(12)).foregroundStyle(Theme.faint).frame(
                width: 40, alignment: .trailing)
          }
          .contentShape(Rectangle())
          .opacity(focus == nil || focus == type ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(minutes == 0)
      }
      if focus != nil {
        Button("All media") { focus = nil }.buttonStyle(.plain)
          .font(Theme.sans(13)).foregroundStyle(Theme.gold).padding(.top, 4)
      }
    }
    .frame(maxWidth: isCompact ? .infinity : Theme.size(260))
  }

  @ViewBuilder
  private func reflectionRate(_ stats: Stats) -> some View {
    if let rate = stats.reflectionRate {
      number(Percent.text(rate), String(localized: "of entries have a takeaway"))
    }
  }

  /// 5★ to 1★ with a bar each. On a Mac the track is 150 pt; on iPhone it takes the room left
  /// beside the pie.
  private func ratingSpread(_ stats: Stats) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      let most = max(1, stats.ratingCounts.values.max() ?? 1)
      ForEach((1...5).reversed(), id: \.self) { stars in
        let count = stats.ratingCounts[stars] ?? 0
        let share = CGFloat(count) / CGFloat(most)
        HStack(spacing: 8) {
          Text(Theme.stars(stars)).font(Theme.sans(isCompact ? 12 : 14))
            .foregroundStyle(Theme.gold)
            .frame(width: isCompact ? 70 : 82, alignment: .leading)
          Capsule().fill(Theme.raised)
            .frame(width: isCompact ? nil : 150, height: 7)
            .frame(maxWidth: isCompact ? .infinity : nil)
            .overlay(alignment: .leading) {
              GeometryReader { track in
                Capsule().fill(Theme.gold.opacity(0.7))
                  .frame(width: track.size.width * share)
              }
            }
          Text("\(count)").font(Theme.sans(isCompact ? 12 : 13)).foregroundStyle(Theme.muted)
            .monospacedDigit().frame(minWidth: 18, alignment: .trailing)
        }
      }
    }
  }

  private func number(_ value: String, _ caption: String) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(value).font(Theme.sans(22, .bold))
      Text(caption).font(Theme.sans(12)).foregroundStyle(Theme.muted)
    }
  }

  private func monthBars(_ stats: Stats) -> some View {
    let unit: Calendar.Component = stats.barUnit == .day ? .day : .month
    return VStack(alignment: .leading, spacing: 10) {
      Text(stats.barUnit == .day ? "Hours per day" : "Hours per month")
        .font(Theme.sans(15, .semibold)).foregroundStyle(Theme.muted)
      Chart {
        ForEach(stats.bars) { bar in
          ForEach(MediaType.ordered, id: \.self) { type in
            if focus == nil || focus == type, let minutes = bar.minutes[type] {
              BarMark(
                x: .value("Date", bar.start, unit: unit),
                y: .value("Hours", Double(minutes) / 60),
                width: .ratio(0.7)
              )
              .foregroundStyle(Theme.colour(for: type))
            }
          }
        }
      }
      // Every day or month of the period, empty ones too, so one busy bar doesn't fill the
      // width.
      .chartXScale(domain: barDomain(stats, unit: unit))
      .chartXAxis {
        if stats.barUnit == .day {
          AxisMarks(values: .stride(by: .day, count: 5)) { _ in
            AxisValueLabel(format: .dateTime.day()).foregroundStyle(Theme.muted)
          }
        } else {
          AxisMarks(values: .stride(by: .month, count: stats.bars.count > 14 ? 3 : 1)) { _ in
            AxisValueLabel(format: .dateTime.month(.abbreviated)).foregroundStyle(Theme.muted)
          }
        }
      }
      .chartYAxis {
        AxisMarks { value in
          AxisGridLine().foregroundStyle(Theme.line)
          AxisValueLabel {
            if let hours = value.as(Double.self) { Text("\(Int(hours)) h") }
          }
          .foregroundStyle(Theme.muted)
        }
      }
      .frame(height: Theme.size(200))
    }
  }

  private func barDomain(_ stats: Stats, unit: Calendar.Component) -> ClosedRange<Date> {
    let first = stats.bars.first?.start ?? Date()
    // This month runs to its last day, so the bars keep their width as the month fills up.
    let end =
      stats.barUnit == .day
      ? Calendar.current.dateInterval(of: .month, for: first)?.end ?? first
      : Calendar.current.date(byAdding: unit, value: 1, to: stats.bars.last?.start ?? first)
        ?? first
    return first...end
  }

  private func toggle(_ type: MediaType) {
    withAnimation(.easeOut(duration: 0.2)) { focus = focus == type ? nil : type }
  }

  static func name(_ period: StatsPeriod) -> String {
    switch period {
    case .thisMonth: String(localized: "This month")
    case .thisYear: String(localized: "This year")
    case .allTime: String(localized: "All time")
    }
  }
}

/// One medium in detail: length spread, top creators, and fiction or genres where they apply.
struct MediumDetail: View {
  let breakdown: MediumBreakdown
  let openPerson: (String) -> Void
  let close: () -> Void

  private var colour: Color { Theme.colour(for: breakdown.mediaType) }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Text(Theme.pluralName(for: breakdown.mediaType)).font(Theme.sans(20, .bold))
          .foregroundStyle(colour)
        Text(facts).font(Theme.sans(13)).foregroundStyle(Theme.muted)
        Spacer()
        Button("All media", action: close).buttonStyle(.plain)
          .font(Theme.sans(13)).foregroundStyle(Theme.gold)
      }
      AdaptiveStack(spacing: 28) {
        section("Length") {
          let most = max(0.0001, breakdown.lengthBuckets.map(\.share).max() ?? 1)
          ForEach(Array(breakdown.lengthBuckets.enumerated()), id: \.offset) { _, bucket in
            bar(label(bucket), value: Percent.text(bucket.share), share: bucket.share / most)
          }
          if breakdown.entriesWithoutLength > 0 {
            Text("\(breakdown.entriesWithoutLength) without a length").font(Theme.sans(12))
              .foregroundStyle(Theme.faint)
          }
        }
        if !breakdown.topCreators.isEmpty {
          section(creatorsTitle) {
            ForEach(breakdown.topCreators, id: \.name) { creator in
              Button {
                openPerson(creator.name)
              } label: {
                bar(creator.name, value: Percent.text(creator.share), share: creator.share)
              }
              .buttonStyle(.plain)
              .help(Text("Open in Voices"))
            }
          }
        }
        if let fiction = breakdown.fiction {
          section("Fiction and non-fiction") {
            bar(
              String(localized: "Fiction"), value: Percent.text(fiction.fictionShare),
              share: fiction.fictionShare)
            bar(
              String(localized: "Non-fiction"), value: Percent.text(fiction.nonFictionShare),
              share: fiction.nonFictionShare)
            if fiction.unknownMinutes > 0 {
              bar(
                String(localized: "Unknown"), value: Percent.text(fiction.unknownShare),
                share: fiction.unknownShare, dim: true)
            }
          }
        }
        if !breakdown.genres.isEmpty {
          section("Genres") {
            ForEach(breakdown.genres, id: \.name) { genre in
              bar(
                genre.name ?? String(localized: "Unknown"), value: Percent.text(genre.share),
                share: genre.share, dim: genre.name == nil)
            }
          }
        }
      }
    }
    .padding(22)
    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
    .transition(.opacity)
  }

  private var facts: String {
    var parts: [String] = []
    if let pages = breakdown.averagePages { parts.append(String(localized: "avg \(pages) pages")) }
    if let minutes = breakdown.averageMinutes {
      parts.append(String(localized: "avg \(Theme.duration(minutes))"))
    }
    if let rate = breakdown.reflectionRate {
      parts.append(String(localized: "\(Percent.number(rate)) % with a takeaway"))
    }
    if let rating = breakdown.averageRating {
      parts.append(String(localized: "avg \(Theme.stars(Int(rating.rounded())))"))
    }
    return parts.joined(separator: " · ")
  }

  private var creatorsTitle: LocalizedStringKey {
    switch breakdown.mediaType {
    case .book: "Top authors"
    case .podcastEpisode: "Top shows"
    case .video: "Top channels"
    case .article: "Top sites"
    case .film: "Top directors"
    case .series: "Top series"
    }
  }

  private func section<Content: View>(
    _ title: LocalizedStringKey, @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(Theme.sans(13, .semibold)).foregroundStyle(Theme.muted)
      content()
    }
    .frame(minWidth: 200, maxWidth: 280, alignment: .leading)
  }

  private func bar(_ label: String, value: String, share: Double, dim: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack {
        Text(label).font(Theme.sans(13)).lineLimit(1)
        Spacer(minLength: 8)
        Text(value).font(Theme.sans(12)).foregroundStyle(Theme.muted).monospacedDigit()
      }
      GeometryReader { geometry in
        ZStack(alignment: .leading) {
          Capsule().fill(Theme.raised)
          Capsule().fill(dim ? Theme.faint : colour)
            .frame(width: geometry.size.width * share)
        }
      }
      .frame(height: 4)
    }
    .contentShape(Rectangle())
  }

  private func label(_ bucket: LengthBucket) -> String {
    LengthBucketLabel.text(
      from: bucket.lowerBound, to: bucket.upperBound,
      inPages: breakdown.mediaType.measuresLengthInPages)
  }
}

/// Which slice of the donut a click landed on. Slices run clockwise from 12 o'clock, in order;
/// clicks in the hole or outside the ring hit nothing.
enum PieHit {
  static func medium(
    at point: CGPoint, in size: CGSize, innerRatio: Double, slices: [(MediaType, Int)]
  ) -> MediaType? {
    let dx = point.x - size.width / 2
    let dy = point.y - size.height / 2
    let distance = (dx * dx + dy * dy).squareRoot()
    let outer = min(size.width, size.height) / 2
    guard distance <= outer, distance >= outer * innerRatio else { return nil }
    var angle = atan2(dx, -dy)  // 0 at 12 o'clock, clockwise
    if angle < 0 { angle += 2 * .pi }
    let total = Double(slices.map(\.1).reduce(0, +))
    guard total > 0 else { return nil }
    let target = angle / (2 * .pi) * total
    var running = 0.0
    for (type, minutes) in slices {
      running += Double(minutes)
      if target < running { return type }
    }
    return slices.last?.0
  }
}

/// A share (0–1) as a whole percent: "43 %".
enum Percent {
  static func number(_ share: Double) -> Int { Int((share * 100).rounded()) }
  static func text(_ share: Double) -> String { "\(number(share)) %" }
}
