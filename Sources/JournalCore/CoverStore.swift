import CoreGraphics
import CoreImage
import CryptoKit
import Foundation
import ImageIO
import os

/// Covers, fetched once and kept: the downloaded file on disk (in Caches, so the system may
/// clear it under pressure) and a copy shrunk to card size in memory. A cover already in
/// memory shows without waiting; one on disk needs no network.
public actor CoverStore {
  public static let shared = CoverStore(
    directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appending(path: "Covers"))

  private let directory: URL
  private let transport: any HTTPTransport
  private let maxPixelSize: Int
  private let now: @Sendable () -> Date
  private let memory = MemoryCache()
  private var inFlight: [URL: Task<CGImage?, Never>] = [:]
  /// Where pictures of one's own (`mull-cover:<name>`) live: the journal's `ownCoversFolder`.
  /// Set without waiting, so it's there before the first cover is asked for.
  private nonisolated let ownCovers = OSAllocatedUnfairLock<URL?>(initialState: nil)

  /// Reads pictures of one's own from the journal's folder from now on.
  public nonisolated func setOwnCoversFolder(_ folder: URL) {
    ownCovers.withLock { $0 = folder }
  }

  /// `maxPixelSize` is the longest side kept in memory: a 150 pt card at 2× needs about 300.
  public init(
    directory: URL, transport: any HTTPTransport = URLSessionTransport(), maxPixelSize: Int = 360,
    now: @escaping @Sendable () -> Date = { Date() }
  ) {
    self.directory = directory
    self.transport = transport
    self.maxPixelSize = maxPixelSize
    self.now = now
  }

  /// The cover if it's already in memory, without waiting (for a card's first frame).
  public nonisolated func cachedImage(for url: URL) -> CGImage? {
    memory.image(for: url)
  }

  /// A small (48 px), already blurred copy of a cached cover, made once. Stretched to fill a
  /// panel it looks like a heavy blur, without blurring the real image on every frame.
  public nonisolated func backdrop(for url: URL) -> CGImage? {
    if let blurred = memory.backdrop(for: url) { return blurred }
    guard let image = memory.image(for: url), let small = Self.shrink(image, longestSide: 48),
      let blurred = Self.blur(small)
    else { return nil }
    memory.insertBackdrop(blurred, for: url)
    return blurred
  }

  /// The black-and-white copy of a cover, if it was made already (for a slot's first frame).
  public nonisolated func cachedGrey(for url: URL, longestSide: Int = 200) -> CGImage? {
    memory.grey(for: url, side: longestSide)
  }

  /// A black-and-white copy of a cover, made once and off the main thread: small (a slot's
  /// size) for a collection's slot not yet logged, larger for a collection's own cover.
  public func grey(for url: URL, longestSide: Int = 200) async -> CGImage? {
    if let grey = memory.grey(for: url, side: longestSide) { return grey }
    guard let image = await image(for: url),
      let grey = Self.shrink(image, longestSide: longestSide).flatMap(Self.desaturate)
    else { return nil }
    memory.insertGrey(grey, for: url, side: longestSide)
    return grey
  }

  static func desaturate(_ image: CGImage) -> CGImage? {
    let input = CIImage(cgImage: image)
    let output = input.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
    return imageContext.createCGImage(output, from: input.extent)
  }

  private static let imageContext = CIContext(options: [.useSoftwareRenderer: false])

  /// Gaussian blur, edges clamped so the borders don't fade to transparent.
  static func blur(_ image: CGImage) -> CGImage? {
    let input = CIImage(cgImage: image)
    let output = input.clampedToExtent()
      .applyingGaussianBlur(sigma: 3)
      .cropped(to: input.extent)
    return imageContext.createCGImage(output, from: input.extent)
  }

  static func shrink(_ image: CGImage, longestSide: Int) -> CGImage? {
    let scale = Double(longestSide) / Double(max(image.width, image.height))
    let width = max(1, Int((Double(image.width) * scale).rounded()))
    let height = max(1, Int((Double(image.height) * scale).rounded()))
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.interpolationQuality = .medium
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()
  }

  /// Memory, then disk, then the network. `nil` if it can't be fetched or isn't an image; a
  /// failure isn't remembered, so the next request tries again.
  public func image(for url: URL) async -> CGImage? {
    if let image = memory.image(for: url) { return image }
    if let running = inFlight[url] { return await running.value }
    let task = Task { await load(url) }
    inFlight[url] = task
    let image = await task.value
    inFlight[url] = nil
    return image
  }

  /// Fetches every cover not cached yet, a few at a time, so covers further down the gallery
  /// are ready before they scroll into view.
  public func prefetch(_ urls: [URL], concurrency: Int = 8) async {
    var seen = Set<URL>()
    let missing = urls.filter { seen.insert($0).inserted && memory.image(for: $0) == nil }
    await withTaskGroup(of: Void.self) { group in
      var next = missing.makeIterator()
      for _ in 0..<concurrency {
        guard let url = next.next() else { break }
        group.addTask { _ = await self.image(for: url) }
      }
      while await group.next() != nil {
        if let url = next.next() { group.addTask { _ = await self.image(for: url) } }
      }
    }
  }

  /// Empties the cache, on disk and in memory; returns the bytes freed. Covers are fetched
  /// again when next needed (the app prefetches them straight away).
  @discardableResult
  public func clear() -> Int {
    for task in inFlight.values { task.cancel() }
    inFlight = [:]
    memory.removeAll()
    let files =
      (try? FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
    let bytes = files.reduce(0) {
      $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
    try? FileManager.default.removeItem(at: directory)
    return bytes
  }

  private func load(_ url: URL) async -> CGImage? {
    if url.scheme == OwnCover.scheme {
      // Already on disk and kept by the journal: no copy in the cache.
      guard let folder = ownCovers.withLock({ $0 }), let name = OwnCover.fileName(of: url),
        let data = try? Data(contentsOf: folder.appending(path: name)),
        let image = downsample(data)
      else { return nil }
      memory.insert(image, for: url)
      return image
    }
    // Covers come from the web: a `file:` link (a page can name one) never reads this device.
    guard url.isOnTheWeb else { return nil }
    let file = directory.appending(path: Self.fileName(for: url))
    let expired = isExpired(file, of: url)
    if !expired, let data = try? Data(contentsOf: file), let image = downsample(data) {
      memory.insert(image, for: url)
      return image
    }
    guard let data = try? await transport.data(from: url), let image = downsample(data) else {
      // Not refreshed: deleted, as YouTube's terms ask.
      if expired { try? FileManager.default.removeItem(at: file) }
      return nil
    }
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try? data.write(to: file, options: .atomic)
    memory.insert(image, for: url)
    return image
  }

  /// YouTube's thumbnails are API data, kept at most 30 days before being refreshed or deleted
  /// (YouTube API Services Developer Policies III.E.4). Other covers are kept until cleared.
  private func isExpired(_ file: URL, of url: URL) -> Bool {
    guard url.host()?.hasSuffix("ytimg.com") == true,
      let saved = try? file.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate
    else { return false }
    return now().timeIntervalSince(saved) > Self.youTubeKeepFor
  }

  static let youTubeKeepFor: TimeInterval = 30 * 24 * 3600

  /// Decodes straight to the needed size (much cheaper than decoding the full image).
  private func downsample(_ data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }

  static func fileName(for url: URL) -> String {
    SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
  }
}

/// Thread-safe (NSCache is), so cards can read it synchronously.
private final class MemoryCache: @unchecked Sendable {
  private let cache: NSCache<NSURL, CGImage> = {
    let cache = NSCache<NSURL, CGImage>()
    cache.countLimit = 600
    return cache
  }()

  private let backdrops = NSCache<NSURL, CGImage>()
  /// Keyed by size and address ("200 https://…").
  private let greys: NSCache<NSString, CGImage> = {
    let cache = NSCache<NSString, CGImage>()
    cache.countLimit = 600
    return cache
  }()

  func image(for url: URL) -> CGImage? { cache.object(forKey: url as NSURL) }
  func insert(_ image: CGImage, for url: URL) { cache.setObject(image, forKey: url as NSURL) }
  func backdrop(for url: URL) -> CGImage? { backdrops.object(forKey: url as NSURL) }
  func grey(for url: URL, side: Int) -> CGImage? { greys.object(forKey: Self.key(url, side)) }
  func insertGrey(_ image: CGImage, for url: URL, side: Int) {
    greys.setObject(image, forKey: Self.key(url, side))
  }
  private static func key(_ url: URL, _ side: Int) -> NSString {
    "\(side) \(url.absoluteString)" as NSString
  }
  func removeAll() {
    cache.removeAllObjects()
    backdrops.removeAllObjects()
    greys.removeAllObjects()
  }
  func insertBackdrop(_ image: CGImage, for url: URL) {
    backdrops.setObject(image, forKey: url as NSURL)
  }
}

extension URL {
  /// An http or https address: the only covers fetched. Pages and feeds are written by anyone
  /// and can name a file on this device or another scheme.
  var isOnTheWeb: Bool { ["http", "https"].contains(scheme?.lowercased()) }
}
