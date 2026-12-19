import Foundation

/// Writes an exported vault into a folder: reads the notes already there, plans the changes
/// (see `VaultPlan`), and applies them. Notes mull didn't create are never touched.
public enum VaultWriter {
  @discardableResult
  public static func export(_ files: [ExportFile], to folder: URL) throws -> [VaultPlan.Operation] {
    let plan = VaultPlan.make(export: files, existing: try existingNotes(in: folder))
    let manager = FileManager.default
    for operation in plan {
      switch operation {
      case .move(let from, let to):
        let target = folder.appendingPathComponent(to)
        try manager.createDirectory(
          at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try manager.moveItem(at: folder.appendingPathComponent(from), to: target)
      case .write(let path, let contents):
        let target = folder.appendingPathComponent(path)
        try manager.createDirectory(
          at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: target, atomically: true, encoding: .utf8)
      }
    }
    return plan
  }

  /// Vault-relative paths of the `.md` files in the folders mull writes to.
  static func existingNotes(in folder: URL) throws -> [String: String] {
    var notes: [String: String] = [:]
    for subfolder in ["Items", "People", "Collections", "Templates"] {
      let directory = folder.appendingPathComponent(subfolder)
      let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
      for name in names where name.hasSuffix(".md") {
        notes["\(subfolder)/\(name)"] = try? String(
          contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
      }
    }
    return notes
  }
}
