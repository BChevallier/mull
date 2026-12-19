import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import JournalCore

/// A plain PNG of the given size, standing in for a downloaded cover.
func pngData(width: Int, height: Int) -> Data {
  let context = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  context.setFillColor(red: 0.8, green: 0.6, blue: 0.3, alpha: 1)
  context.fill(CGRect(x: 0, y: 0, width: width, height: height))
  let data = NSMutableData()
  let destination = CGImageDestinationCreateWithData(
    data, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(destination, context.makeImage()!, nil)
  CGImageDestinationFinalize(destination)
  return data as Data
}

@Suite struct CoverStoreTests {
  private let cover = URL(string: "https://covers.example/b/1-L.jpg")!

  private func folder() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "covers-\(UUID().uuidString)")
  }

  @Test func fetchesOnceThenServesFromMemory() async throws {
    let transport = FakeTransport(pngData(width: 400, height: 600))
    let store = CoverStore(directory: folder(), transport: transport)

    let first = await store.image(for: cover)
    let second = await store.image(for: cover)

    #expect(first != nil && second != nil)
    #expect(transport.requested.count == 1)
    #expect(store.cachedImage(for: cover) != nil)  // ready without waiting
  }

  /// Covers come from the web: a stored `file:` or other link is never read.
  @Test(arguments: ["file:///etc/hosts", "ftp://example.com/c.jpg", "data:image/png;base64,AAAA"])
  func aCoverThatIsntOnTheWebIsNeverFetched(link: String) async throws {
    let transport = FakeTransport(pngData(width: 40, height: 60))
    let store = CoverStore(directory: folder(), transport: transport)

    #expect(await store.image(for: try #require(URL(string: link))) == nil)
    #expect(transport.requested.isEmpty)
  }

  /// A picture of one's own (`mull-cover:`) is read from the journal's folder, never fetched.
  @Test func readsPicturesOfOnesOwnFromTheJournalsFolder() async throws {
    let own = folder()
    try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
    try pngData(width: 40, height: 60).write(to: own.appending(path: "mine.png"))
    let transport = FakeTransport(failing: URLError(.notConnectedToInternet))
    let store = CoverStore(directory: folder(), transport: transport)
    store.setOwnCoversFolder(own)

    #expect(await store.image(for: URL(string: "mull-cover:mine.png")!) != nil)
    #expect(await store.image(for: URL(string: "mull-cover:missing.png")!) == nil)
    #expect(transport.requested.isEmpty)
  }

  @Test func keepsCoversOnDiskAcrossLaunches() async throws {
    let directory = folder()
    _ = await CoverStore(
      directory: directory, transport: FakeTransport(pngData(width: 40, height: 60))
    ).image(for: cover)

    let offline = CoverStore(
      directory: directory, transport: FakeTransport(failing: URLError(.notConnectedToInternet)))

    #expect(await offline.image(for: cover) != nil)
  }

  /// YouTube lets API data be kept 30 days, then refreshed or deleted: an older thumbnail on
  /// disk is fetched again, and dropped when YouTube no longer has it.
  @Test func aYouTubeThumbnailIsFetchedAgainAfter30Days() async throws {
    let directory = folder()
    let thumbnail = URL(string: "https://i.ytimg.com/vi/abc/hqdefault.jpg")!
    var day = Date(timeIntervalSince1970: 0)
    _ = await CoverStore(
      directory: directory, transport: FakeTransport(pngData(width: 40, height: 30))
    ).image(for: thumbnail)
    let file = directory.appending(path: CoverStore.fileName(for: thumbnail))
    try FileManager.default.setAttributes([.modificationDate: day], ofItemAtPath: file.path)

    day += 29 * 24 * 3600
    let soon = FakeTransport(pngData(width: 40, height: 30))
    let atDay29 = day
    _ = await CoverStore(directory: directory, transport: soon, now: { atDay29 })
      .image(for: thumbnail)
    #expect(soon.requested.isEmpty)

    day += 2 * 24 * 3600
    let atDay31 = day
    let later = FakeTransport(pngData(width: 40, height: 30))
    #expect(
      await CoverStore(directory: directory, transport: later, now: { atDay31 })
        .image(for: thumbnail) != nil)
    #expect(later.requested == [thumbnail])
    try FileManager.default.setAttributes([.modificationDate: day], ofItemAtPath: file.path)

    day += 31 * 24 * 3600
    let atDay62 = day
    let gone = FakeTransport(failing: HTTPError(statusCode: 404))
    #expect(
      await CoverStore(directory: directory, transport: gone, now: { atDay62 })
        .image(for: thumbnail) == nil)
    #expect(!FileManager.default.fileExists(atPath: file.path))
  }

  /// Other covers aren't API data: kept until the cache is cleared.
  @Test func otherCoversStayOnDisk() async throws {
    let directory = folder()
    _ = await CoverStore(
      directory: directory, transport: FakeTransport(pngData(width: 40, height: 60))
    ).image(for: cover)
    let farLater = Date().addingTimeInterval(365 * 24 * 3600)
    let offline = CoverStore(
      directory: directory, transport: FakeTransport(failing: URLError(.notConnectedToInternet)),
      now: { farLater })

    #expect(await offline.image(for: cover) != nil)
  }

  @Test func shrinksCoversToTheSizeTheCardsNeed() async throws {
    let store = CoverStore(
      directory: folder(), transport: FakeTransport(pngData(width: 1_000, height: 1_500)),
      maxPixelSize: 300)

    let image = try #require(await store.image(for: cover))

    #expect(max(image.width, image.height) == 300)
    #expect(image.width == 200)  // proportions kept
  }

  @Test func aFailedDownloadIsTriedAgainLater() async throws {
    let directory = folder()
    let failing = CoverStore(
      directory: directory, transport: FakeTransport(failing: URLError(.timedOut)))
    #expect(await failing.image(for: cover) == nil)

    let working = CoverStore(
      directory: directory, transport: FakeTransport(pngData(width: 40, height: 60)))
    #expect(await working.image(for: cover) != nil)
  }

  @Test func notAnImageGivesNothing() async throws {
    let store = CoverStore(directory: folder(), transport: FakeTransport(Data("<html>".utf8)))
    #expect(await store.image(for: cover) == nil)
  }

  @Test func prefetchFetchesOnlyWhatIsMissing() async throws {
    let transport = FakeTransport(pngData(width: 40, height: 60))
    let store = CoverStore(directory: folder(), transport: transport)
    let urls = (1...5).map { URL(string: "https://covers.example/b/\($0)-L.jpg")! }
    _ = await store.image(for: urls[0])

    await store.prefetch(urls + [urls[1]])

    #expect(transport.requested.count == 5)  // 1 earlier + 4 missing, duplicates ignored
    #expect(urls.allSatisfy { store.cachedImage(for: $0) != nil })
  }

  @Test func backdropIsASmallCopyOfACachedCover() async throws {
    let store = CoverStore(
      directory: folder(), transport: FakeTransport(pngData(width: 400, height: 600)))
    #expect(store.backdrop(for: cover) == nil)  // nothing cached yet

    _ = await store.image(for: cover)
    let tiny = try #require(store.backdrop(for: cover))

    #expect(tiny.height == 48 && tiny.width == 32)
  }

  /// A slot not yet logged shows its cover in black and white: a small grey copy, made once.
  @Test func aGreyCopyHasNoColourLeft() async throws {
    let store = CoverStore(
      directory: folder(), transport: FakeTransport(pngData(width: 400, height: 600)))
    #expect(store.cachedGrey(for: cover) == nil)  // not made yet

    let grey = try #require(await store.grey(for: cover))

    #expect(grey.height == 200 && grey.width == 133)
    let pixel = try #require(Self.pixel(grey))
    #expect(abs(Int(pixel.r) - Int(pixel.g)) <= 1 && abs(Int(pixel.g) - Int(pixel.b)) <= 1)
    #expect(store.cachedGrey(for: cover) === grey)
  }

  /// A collection's cover is drawn large in its wall's header: its grey copy is the header's
  /// size, kept apart from the slots' small one, and made from the disk copy when offline.
  @Test func aLargeGreyCopyForTheHeaderWorksOffline() async throws {
    let directory = folder()
    let online = CoverStore(
      directory: directory, transport: FakeTransport(pngData(width: 400, height: 600)))
    _ = try #require(await online.grey(for: cover))

    let large = try #require(await online.grey(for: cover, longestSide: 360))
    #expect(large.height == 360)
    #expect(online.cachedGrey(for: cover, longestSide: 360) === large)
    #expect(online.cachedGrey(for: cover)?.height == 200)

    let offline = CoverStore(directory: directory, transport: FakeTransport(failing: Offline()))
    #expect(await offline.grey(for: cover, longestSide: 360)?.height == 360)
  }

  /// The colour of the top-left pixel, as 8-bit RGB.
  private static func pixel(_ image: CGImage) -> (r: UInt8, g: UInt8, b: UInt8)? {
    var bytes = [UInt8](repeating: 0, count: 4)
    guard
      let context = CGContext(
        data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return (bytes[0], bytes[1], bytes[2])
  }

  @Test func clearingEmptiesDiskAndMemoryAndCoversComeBack() async throws {
    let directory = folder()
    let transport = FakeTransport(pngData(width: 40, height: 60))
    let store = CoverStore(directory: directory, transport: transport)
    let urls = (1...3).map { URL(string: "https://covers.example/b/\($0)-L.jpg")! }
    await store.prefetch(urls)
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path()).count == 3)

    let freed = await store.clear()

    #expect(freed > 0)
    #expect(urls.allSatisfy { store.cachedImage(for: $0) == nil && store.backdrop(for: $0) == nil })
    #expect(!FileManager.default.fileExists(atPath: directory.path()))

    await store.prefetch(urls)  // what the app does right after clearing

    #expect(transport.requested.count == 6)  // downloaded again, not served from a stale copy
    #expect(urls.allSatisfy { store.cachedImage(for: $0) != nil })
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path()).count == 3)
  }

  @Test func simultaneousRequestsShareOneDownload() async throws {
    let transport = FakeTransport(pngData(width: 40, height: 60))
    let store = CoverStore(directory: folder(), transport: transport)

    async let a = store.image(for: cover)
    async let b = store.image(for: cover)
    _ = await (a, b)

    #expect(transport.requested.count == 1)
  }
}
