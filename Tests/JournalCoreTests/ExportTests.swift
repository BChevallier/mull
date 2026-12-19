import Foundation
import Testing

@testable import JournalCore

@MainActor
@Suite struct VaultExportTests {
  private func journalWithSchachnovelle() throws -> (Journal, LoggedItem) {
    let journal = try makeJournal()
    let item = try journal.logItem(
      Candidate(
        title: "Schachnovelle", creator: "Stefan Zweig", mediaType: .book, year: 1943,
        coverURL: nil, sourceURL: URL(string: "https://openlibrary.org/works/OL28429W"),
        externalID: "openlibrary:/works/OL28429W", durationMinutes: 132))
    var reflection = try journal.savedReflection(for: item.id)
    reflection.rating = 4
    reflection.tags = ["chess", "isolation"]
    reflection.fields[0].answer = "Isolation can sharpen a mind, then break it."
    reflection.fields.append(
      ReflectionField(kind: .custom, prompt: "Would I reread it?", answer: "Yes"))
    try journal.saveReflection(reflection, for: item.id)
    return (journal, item)
  }

  private func file(_ path: String, in files: [ExportFile]) throws -> String {
    try #require(files.first { $0.path == path }, "missing \(path)").contents
  }

  @Test func oneNotePerItemWithFrontmatterAndSections() throws {
    let (journal, item) = try journalWithSchachnovelle()

    let note = try file("Items/Schachnovelle (book).md", in: try journal.exportVault())

    #expect(note.hasPrefix("---\n"))
    #expect(note.contains("type: book"))
    #expect(note.contains("creator: \"[[Stefan Zweig]]\""))
    #expect(note.contains("rating: 4"))
    #expect(note.contains("tags: [\"chess\", \"isolation\"]"))
    #expect(note.contains("mull_id: \(item.id.uuidString)"))
    #expect(note.contains("## Takeaways\n- Isolation can sharpen a mind, then break it."))
    #expect(note.contains("## Would I reread it?\nYes"))
    // Empty fields are left out.
    #expect(!note.contains("How does this connect"))
  }

  @Test func creatorsAreLinkedNotes() throws {
    let (journal, _) = try journalWithSchachnovelle()

    let person = try file("People/Stefan Zweig.md", in: try journal.exportVault())

    #expect(person.contains("[[Schachnovelle (book)]]"))
  }

  @Test func templatesFollowTheDefaults() throws {
    let journal = try makeJournal()
    try journal.makeDefault(
      Reflection(fields: [
        ReflectionField(kind: .takeaway), ReflectionField(kind: .custom, prompt: "Best quote?"),
      ]), for: .podcastEpisode)

    let files = try journal.exportVault()
    let podcast = try file("Templates/Podcast.md", in: files)
    let book = try file("Templates/Book.md", in: files)

    #expect(podcast.contains("## Takeaways") && podcast.contains("## Best quote?"))
    #expect(book.contains("## How does this connect to something you already know?"))
    #expect(files.contains { $0.path == "Templates/Session.md" })
  }

  @Test func sessionsAreIncluded() throws {
    let (journal, item) = try journalWithSchachnovelle()
    let session = try journal.logSession(on: item.id, label: "first half")
    var reflection = session.reflection
    reflection.fields[0].answer = "Dr. B's chess in the cell."
    try journal.saveSession(session.id, label: "first half", reflection: reflection)

    let note = try file("Items/Schachnovelle (book).md", in: try journal.exportVault())

    #expect(note.contains("## Sessions"))
    #expect(note.contains("### first half"))
    #expect(note.contains("- Dr. B's chess in the cell."))
  }

  @Test func namesAreSafeForEveryFileSystem() throws {
    let journal = try makeJournal()
    try journal.logItem(title: "AC/DC: Live? #1 [remastered]", mediaType: .video)

    let paths = try journal.exportVault().map(\.path)

    #expect(paths.contains("Items/ACDC Live 1 remastered (video).md"))
  }
}

@Suite struct ReexportPlanTests {
  let id = "7C8D1C51-4B0E-4C8A-9C1B-1C1B1C1B1C1B"

  @Test func newNotesAreWritten() {
    let plan = VaultPlan.make(
      export: [ExportFile(path: "Items/A (book).md", contents: "mull_id: \(id)\nnew")],
      existing: [:])
    #expect(plan == [.write(path: "Items/A (book).md", contents: "mull_id: \(id)\nnew")])
  }

  @Test func aRenamedItemMovesItsNoteInsteadOfDuplicatingIt() {
    let plan = VaultPlan.make(
      export: [
        ExportFile(path: "Items/New title (book).md", contents: "mull_id: \(id)\nv2")
      ],
      existing: ["Items/Old title (book).md": "mull_id: \(id)\nv1"])
    #expect(
      plan == [
        .move(from: "Items/Old title (book).md", to: "Items/New title (book).md"),
        .write(path: "Items/New title (book).md", contents: "mull_id: \(id)\nv2"),
      ])
  }

  @Test func unchangedNotesAndYourOwnNotesAreLeftAlone() {
    let note = "mull_id: \(id)\nsame"
    let plan = VaultPlan.make(
      export: [ExportFile(path: "Items/A (book).md", contents: note)],
      existing: ["Items/A (book).md": note, "Items/My own note.md": "hand written"])
    #expect(plan.isEmpty)
  }

  /// A note at mull's path that mull didn't write (no `mull_id`, or another one) is kept, and
  /// mull's note goes next to it.
  @Test(arguments: ["my own notes on him", "---\nmull_id: person-Someone else\n---"])
  func aNoteThatIsntMullsIsNeverOverwritten(text: String) {
    let ours = "---\nmull_id: person-Frank Herbert\n---\n\n# Frank Herbert"
    let plan = VaultPlan.make(
      export: [ExportFile(path: "People/Frank Herbert.md", contents: ours)],
      existing: ["People/Frank Herbert.md": text])
    #expect(plan == [.write(path: "People/Frank Herbert (mull).md", contents: ours)])

    let again = VaultPlan.make(
      export: [ExportFile(path: "People/Frank Herbert.md", contents: ours)],
      existing: ["People/Frank Herbert.md": text, "People/Frank Herbert (mull).md": ours])
    #expect(again.isEmpty)
  }

  @Test func theNextFreeNameIsUsedWhenTheMullNameIsTakenToo() {
    let ours = "mull_id: \(id)\nours"
    let plan = VaultPlan.make(
      export: [ExportFile(path: "Items/A (book).md", contents: ours)],
      existing: ["Items/A (book).md": "mine", "Items/A (book) (mull).md": "also mine"])
    #expect(plan == [.write(path: "Items/A (book) (mull 2).md", contents: ours)])
  }

  @Test func aRenamedItemDoesntMoveOntoSomeoneElsesNote() {
    let plan = VaultPlan.make(
      export: [ExportFile(path: "Items/New (book).md", contents: "mull_id: \(id)\nv2")],
      existing: ["Items/Old (book).md": "mull_id: \(id)\nv1", "Items/New (book).md": "mine"])
    #expect(
      plan == [
        .move(from: "Items/Old (book).md", to: "Items/New (book) (mull).md"),
        .write(path: "Items/New (book) (mull).md", contents: "mull_id: \(id)\nv2"),
      ])
  }

  /// A creator's id has spaces: two people sharing a first name are two notes.
  @Test func peopleWithTheSameFirstNameKeepTheirOwnNotes() {
    let herbert = "---\nmull_id: person-Frank Herbert\n---\n\n# Frank Herbert"
    let miller = "---\nmull_id: person-Frank Miller\n---\n\n# Frank Miller"
    let plan = VaultPlan.make(
      export: [
        ExportFile(path: "People/Frank Herbert.md", contents: herbert),
        ExportFile(path: "People/Frank Miller.md", contents: miller),
      ],
      existing: ["People/Frank Herbert.md": herbert])
    #expect(plan == [.write(path: "People/Frank Miller.md", contents: miller)])
  }

  /// Notes written before the app was renamed carry `afterthought_id`; they're still mull's.
  @Test func aNoteFromBeforeTheRenameIsUpdated() {
    let plan = VaultPlan.make(
      export: [ExportFile(path: "Items/A (book).md", contents: "mull_id: \(id)\nnew")],
      existing: ["Items/A (book).md": "afterthought_id: \(id)\nold"])
    #expect(plan == [.write(path: "Items/A (book).md", contents: "mull_id: \(id)\nnew")])
  }
}

@MainActor
@Suite struct VaultWriterTests {
  @Test func exportingTwiceIntoTheSameFolderUpdatesInsteadOfDuplicating() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(
      at: folder.appendingPathComponent("Items"), withIntermediateDirectories: true)
    try "mine".write(
      to: folder.appendingPathComponent("Items/My own note.md"), atomically: true, encoding: .utf8)
    let journal = try makeJournal()
    try journal.logItem(title: "Tesla", mediaType: .podcastEpisode)

    try VaultWriter.export(try journal.exportVault(), to: folder)
    let secondRun = try VaultWriter.export(try journal.exportVault(), to: folder)

    let items = try FileManager.default.contentsOfDirectory(
      atPath: folder.appendingPathComponent("Items").path)
    #expect(Set(items) == ["Tesla (podcast).md", "My own note.md"])
    #expect(secondRun.isEmpty)
    #expect(
      try String(contentsOf: folder.appendingPathComponent("Items/My own note.md"), encoding: .utf8)
        == "mine")
  }

  @Test func yourOwnNoteOnACreatorSurvivesAndUnchangedCollectionsArentRewritten() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let people = folder.appendingPathComponent("People")
    try FileManager.default.createDirectory(at: people, withIntermediateDirectories: true)
    let mine = people.appendingPathComponent("Frank Herbert.md")
    try "my own notes on him".write(to: mine, atomically: true, encoding: .utf8)
    let journal = try makeJournal()
    _ = try journal.ensureWantTo()
    try journal.logItem(
      Candidate(
        title: "Dune", creator: "Frank Herbert", mediaType: .book, year: nil, coverURL: nil,
        sourceURL: nil, externalID: "d"))

    try VaultWriter.export(try journal.exportVault(), to: folder)
    let secondRun = try VaultWriter.export(try journal.exportVault(), to: folder)

    #expect(try String(contentsOf: mine, encoding: .utf8) == "my own notes on him")
    let ours = try String(
      contentsOf: people.appendingPathComponent("Frank Herbert (mull).md"), encoding: .utf8)
    #expect(ours.contains("[[Dune (book)]]"))
    #expect(secondRun.isEmpty)
  }
}
