import Foundation
import JournalCore
import Testing

@testable import Mull

/// The journal the App Store and README screenshots show: public-domain works only, with
/// their real covers. The covers live in the private repository (docs/app-store/sample-covers,
/// sources in its SOURCES.md); where one is missing (the public repository) a drawn cover
/// stands in, so the render still runs.
@MainActor
func screenshotJournal() async throws -> Journal {
  let journal = try Journal(location: .inMemory)

  // Collections first, the one shown on the wall last: the overview puts the newest on top.
  let vampires = try journal.addCollection(
    FoundCollection(
      kind: .series, title: "Les Vampires", sourceID: "sample:les-vampires",
      slots: vampireEpisodes.enumerated().map { index, episode in
        CollectionSlot(
          id: "sample-episode:\(index + 1)", title: episode.name, mediaType: .series,
          year: 1915, place: CollectionSlot.place(of: episode.place),
          durationMinutes: episode.runtimeMinutes, coverURL: try? screenshotCover("les-vampires"))
      }, coverURL: try screenshotCover("les-vampires")))
  try journal.addCollection(
    FoundCollection(
      kind: .author, title: "Jane Austen", sourceID: "sample:austen",
      slots: [
        "Sense and Sensibility", "Pride and Prejudice", "Mansfield Park", "Emma",
        "Northanger Abbey", "Persuasion",
      ].enumerated().map { index, title in
        CollectionSlot(
          id: "sample-austen:\(index)", title: title, mediaType: .book, year: 1811 + index)
      }, coverURL: try screenshotCover("austen")))
  let alice = try journal.addCollection(
    FoundCollection(
      kind: .bookSeries, title: "Alice", sourceID: "sample:alice",
      slots: [
        CollectionSlot(
          id: "sample-alice:1", title: "Alice's Adventures in Wonderland", mediaType: .book,
          year: 1865, durationMinutes: 150, coverURL: try screenshotCover("alice")),
        CollectionSlot(
          id: "sample-alice:2", title: "Through the Looking-Glass", mediaType: .book,
          year: 1871, durationMinutes: 170),
      ], coverURL: try screenshotCover("alice")))
  let whale = try screenshotCover("whale")
  let podcast = try journal.addCollection(
    FoundCollection(
      kind: .podcast, title: "Moby-Dick, Read Aloud", sourceID: "sample:moby-dick",
      slots: mobyDickChapters.enumerated().map { index, title in
        CollectionSlot(
          id: "sample-chapter:\(index + 1)", title: title, mediaType: .podcastEpisode,
          year: 2026, number: index + 1, durationMinutes: 14 + index * 7 % 23, coverURL: whale)
      }, coverURL: whale))

  // Want to: two things for later.
  try journal.addToWantTo(
    Candidate(
      title: "Moby-Dick", creator: "Herman Melville", mediaType: .book, year: 1851,
      coverURL: try screenshotCover("moby-dick"), sourceURL: nil, externalID: "sample:moby-book"))
  try journal.addToWantTo(
    Candidate(
      title: "The Cabinet of Dr. Caligari", creator: "Robert Wiene", mediaType: .film,
      year: 1920, coverURL: try screenshotCover("caligari"), sourceURL: nil,
      externalID: "sample:caligari", durationMinutes: 77))

  // The library, oldest first: the newest is shown on top.
  for slot in try #require(try journal.collection(alice)).slots {
    try rate(try journal.logSlot(slot.id).id, in: journal, 5)
  }
  let chapters = try #require(try journal.collection(podcast)).slots
  for (index, slot) in chapters.prefix(9).enumerated() {
    let entry = try journal.logSlot(slot.id)
    if index == 1 { try rate(entry.id, in: journal, 5) }
    if index == 8 { try rate(entry.id, in: journal, 4) }
  }
  try journal.saveForLater(try #require(try journal.collection(podcast)?.slots[8].entryID))
  let vampireSlots = try #require(try journal.collection(vampires)).slots
  func logEpisode(_ index: Int, rating: Int? = nil) throws {
    let entry = try journal.logSlot(vampireSlots[index].id)
    try journal.setCover(try screenshotCover("les-vampires"), ofEntry: entry.id)
    if let rating { try rate(entry.id, in: journal, rating) }
  }
  try logEpisode(0)
  try logEpisode(2, rating: 4)
  try log(
    "Self-Reliance", by: "Ralph Waldo Emerson", .article, 1841, 40, cover: "emerson", rating: 4,
    in: journal)
  try log(
    "The Arrival of a Train", by: "Lumière brothers", .video, 1896, 1, cover: "train",
    in: journal)
  try log(
    "Frankenstein", by: "Mary Shelley", .book, 1818, 480, cover: "frankenstein", rating: 4,
    in: journal)
  try log(
    "A Trip to the Moon", by: "Georges Méliès", .film, 1902, 13, cover: "trip-to-the-moon",
    rating: 5, in: journal)
  try logEpisode(6)
  let dracula = try log(
    "Dracula", by: "Bram Stoker", .book, 1897, 900, cover: "dracula", in: journal)
  try journal.setStatus(dracula, .inProgress)
  try log(
    "Pride and Prejudice", by: "Jane Austen", .book, 1813, 660, cover: "pride-and-prejudice",
    rating: 5, in: journal)
  try log(
    "Nosferatu", by: "F. W. Murnau", .film, 1922, 94, cover: "nosferatu", rating: 4,
    in: journal)

  // The entry the second screenshot opens: a few lines written, the review left empty.
  let moon = try #require(try journal.items().first { $0.title == "A Trip to the Moon" })
  var reflection = try journal.savedReflection(for: moon.id)
  func write(_ answer: String, _ kind: FieldKind) {
    if let index = reflection.fields.firstIndex(where: { $0.kind == kind && $0.answer.isEmpty }) {
      reflection.fields[index].answer = answer
    } else {
      reflection.addField(kind)
      if let index = reflection.fields.lastIndex(where: { $0.kind == kind }) {
        reflection.fields[index].answer = answer
      }
    }
  }
  write("The moon is very far away.", .takeaway)
  write("It is (probably) not made of cheese.", .takeaway)
  write(
    "Not at all, but at least it doesn't have copyright anymore. "
      + "Why am I the only one to take copyright seriously!?", .connection)
  try journal.saveReflection(reflection, for: moon.id)

  let covers = try journal.items().compactMap(\.coverURL)
  await CoverStore.shared.prefetch(covers)
  for collection in try journal.collections() {
    if let cover = collection.coverURL { await prefetchCollectionCover(cover) }
    await CoverStore.shared.prefetch(collection.slots.compactMap(\.coverURL))
  }
  return journal
}

/// A cover from docs/app-store/sample-covers, or a drawn one where the file isn't there. The
/// cover store reads only web addresses and pictures of one's own (`mull-cover:<file>`, from
/// its own-covers folder), never a `file:` link: so the picture is copied into a folder of
/// its own, which becomes the store's own-covers folder.
func screenshotCover(_ name: String) throws -> URL {
  let folder = FileManager.default.temporaryDirectory.appending(path: "mull-screenshot-covers")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  CoverStore.shared.setOwnCoversFolder(folder)
  let source = URL(filePath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()
    .appending(path: "docs/app-store/sample-covers/\(name).jpg")
  let copy = folder.appending(path: "\(name).jpg")
  try? FileManager.default.removeItem(at: copy)
  if FileManager.default.fileExists(atPath: source.path()) {
    try FileManager.default.copyItem(at: source, to: copy)
  } else {
    try FileManager.default.copyItem(
      at: try sampleCover("screenshot-\(name)", width: 400, height: 600), to: copy)
  }
  return try #require(URL(string: "\(OwnCover.scheme):\(name).jpg"))
}

@MainActor
@discardableResult
private func log(
  _ title: String, by creator: String, _ type: MediaType, _ year: Int, _ minutes: Int,
  cover: String, rating: Int? = nil, in journal: Journal
) throws -> UUID {
  let item = try journal.logItem(
    Candidate(
      title: title, creator: creator, mediaType: type, year: year,
      coverURL: try screenshotCover(cover), sourceURL: nil, externalID: "sample:\(title)",
      durationMinutes: minutes))
  if let rating { try rate(item.id, in: journal, rating) }
  return item.id
}

@MainActor
private func rate(_ id: UUID, in journal: Journal, _ rating: Int) throws {
  var reflection = try journal.savedReflection(for: id)
  reflection.rating = rating
  try journal.saveReflection(reflection, for: id)
}

/// Louis Feuillade's serial (1915), its ten episodes.
private let vampireEpisodes: [TVEpisode] = [
  ("La Tête coupée", 33), ("La Bague qui tue", 15), ("Le Cryptogramme rouge", 37),
  ("Le Spectre", 32), ("L'Évasion du mort", 37), ("Les Yeux qui fascinent", 55),
  ("Satanas", 47), ("Le Maître de la foudre", 60), ("L'Homme des poisons", 50),
  ("Les Noces sanglantes", 61),
].enumerated().map { index, episode in
  TVEpisode(
    id: nil, place: EpisodePlace(season: 1, episode: index + 1), name: episode.0,
    runtimeMinutes: episode.1, url: nil)
}

/// Moby-Dick's 135 chapters and the epilogue, as Project Gutenberg's text (#2701) names them.
private let mobyDickChapters: [String] = [
  "Loomings",
  "The Carpet-Bag",
  "The Spouter-Inn",
  "The Counterpane",
  "Breakfast",
  "The Street",
  "The Chapel",
  "The Pulpit",
  "The Sermon",
  "A Bosom Friend",
  "Nightgown",
  "Biographical",
  "Wheelbarrow",
  "Nantucket",
  "Chowder",
  "The Ship",
  "The Ramadan",
  "His Mark",
  "The Prophet",
  "All Astir",
  "Going Aboard",
  "Merry Christmas",
  "The Lee Shore",
  "The Advocate",
  "Postscript",
  "Knights and Squires",
  "Knights and Squires",
  "Ahab",
  "Enter Ahab; to Him, Stubb",
  "The Pipe",
  "Queen Mab",
  "Cetology",
  "The Specksnyder",
  "The Cabin-Table",
  "The Mast-Head",
  "The Quarter-Deck",
  "Sunset",
  "Dusk",
  "First Night-Watch",
  "Midnight, Forecastle",
  "Moby Dick",
  "The Whiteness of the Whale",
  "Hark!",
  "The Chart",
  "The Affidavit",
  "Surmises",
  "The Mat-Maker",
  "The First Lowering",
  "The Hyena",
  "Ahab’s Boat and Crew. Fedallah",
  "The Spirit-Spout",
  "The Albatross",
  "The Gam",
  "The Town-Ho’s Story",
  "Of the Monstrous Pictures of Whales",
  "Of the Less Erroneous Pictures of Whales, and the True",
  "Of Whales in Paint; in Teeth; in Wood; in Sheet-Iron; in Stone; in Mountains; in Stars",
  "Brit",
  "Squid",
  "The Line",
  "Stubb Kills a Whale",
  "The Dart",
  "The Crotch",
  "Stubb’s Supper",
  "The Whale as a Dish",
  "The Shark Massacre",
  "Cutting In",
  "The Blanket",
  "The Funeral",
  "The Sphynx",
  "The Jeroboam’s Story",
  "The Monkey-Rope",
  "Stubb and Flask kill a Right Whale; and Then Have a Talk",
  "The Sperm Whale’s Head—Contrasted View",
  "The Right Whale’s Head—Contrasted View",
  "The Battering-Ram",
  "The Great Heidelburgh Tun",
  "Cistern and Buckets",
  "The Prairie",
  "The Nut",
  "The Pequod Meets The Virgin",
  "The Honor and Glory of Whaling",
  "Jonah Historically Regarded",
  "Pitchpoling",
  "The Fountain",
  "The Tail",
  "The Grand Armada",
  "Schools and Schoolmasters",
  "Fast-Fish and Loose-Fish",
  "Heads or Tails",
  "The Pequod Meets The Rose-Bud",
  "Ambergris",
  "The Castaway",
  "A Squeeze of the Hand",
  "The Cassock",
  "The Try-Works",
  "The Lamp",
  "Stowing Down and Clearing Up",
  "The Doubloon",
  "Leg and Arm",
  "The Decanter",
  "A Bower in the Arsacides",
  "Measurement of The Whale’s Skeleton",
  "The Fossil Whale",
  "Does the Whale’s Magnitude Diminish?—Will He Perish?",
  "Ahab’s Leg",
  "The Carpenter",
  "Ahab and the Carpenter",
  "Ahab and Starbuck in the Cabin",
  "Queequeg in His Coffin",
  "The Pacific",
  "The Blacksmith",
  "The Forge",
  "The Gilder",
  "The Pequod Meets The Bachelor",
  "The Dying Whale",
  "The Whale Watch",
  "The Quadrant",
  "The Candles",
  "The Deck Towards the End of the First Night Watch",
  "Midnight.—The Forecastle Bulwarks",
  "Midnight Aloft.—Thunder and Lightning",
  "The Musket",
  "The Needle",
  "The Log and Line",
  "The Life-Buoy",
  "The Deck",
  "The Pequod Meets The Rachel",
  "The Cabin",
  "The Hat",
  "The Pequod Meets The Delight",
  "The Symphony",
  "The Chase—First Day",
  "The Chase—Second Day",
  "The Chase.—Third Day",
  "Epilogue",
]
