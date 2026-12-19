import Foundation

/// How words, titles and names compare, the same in search and in collections: case, accents,
/// "&" and letters written two ways don't count, nor does one slip in a long word.
enum TextMatch {
  /// Case, accents, "&" vs "and" and letters written two ways ("cœur", "coeur") don't matter
  /// ("shadow & bone" is "Shadow and Bone").
  static func normalised(_ text: String) -> String {
    folded(text).replacingOccurrences(of: "&", with: " and ")
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  /// Case, accents and letters written two ways ("cœur", "coeur") don't matter; punctuation
  /// and "&" stay as typed ("R&D" is one word).
  static func folded(_ text: String) -> String {
    let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    return ["œ": "oe", "æ": "ae", "ø": "o", "ł": "l", "đ": "d", "ß": "ss"]
      .reduce(plain) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
  }

  static func words(_ text: String) -> [String] {
    text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }

  /// The same word, or one slip apart (a letter wrong, missing or extra) when both have five
  /// letters or more: "punishement" is "punishment", but "dune" is never "done".
  static func alike(_ a: String, _ b: String) -> Bool {
    a == b || (min(a.count, b.count) >= 5 && editDistance(a, b) <= 1)
  }

  /// Letters to change, add or remove to turn one word into the other.
  static func editDistance(_ a: String, _ b: String) -> Int {
    let (a, b) = (Array(a), Array(b))
    guard !a.isEmpty else { return b.count }
    var previous = Array(0...b.count)
    for i in 1...a.count {
      var current = [i] + Array(repeating: 0, count: b.count)
      for j in stride(from: 1, through: b.count, by: 1) {
        let substitution = previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)
        current[j] = min(previous[j] + 1, current[j - 1] + 1, substitution)
      }
      previous = current
    }
    return previous[b.count]
  }

  /// A name's surname, plain: its last word, "Jr.", "Sr." and "II" skipped ("Martin Luther
  /// King Jr." → "king"). `nil` for a name with no words.
  static func surname(of name: String) -> String? {
    words(normalised(name)).last { !["jr", "sr", "ii", "iii", "iv"].contains($0) }
  }

  /// The same surname, as sources spell it: the same, one letter apart from five letters
  /// ("Gorky", "Gorki"), two from six ("Dostoevsky", "Dostoievski"). Shorter ones ("Li", "Wu",
  /// "King") must match.
  static func sameSurname(_ a: String, _ b: String) -> Bool {
    if a == b { return true }
    let shorter = min(a.count, b.count)
    guard shorter >= 5 else { return false }
    return editDistance(a, b) <= (shorter >= 6 ? 2 : 1)
  }

  /// Whether a creator line names the person with this surname: one of its words is it
  /// ("Mario Puzo & Francis Ford Coppola" names "coppola"), or is it with its particle written
  /// together ("LeGuin" for "guin", "DuMaurier" for "maurier"). A name in another alphabet
  /// doesn't.
  static func names(_ creator: String, surname: String) -> Bool {
    words(normalised(creator)).contains { word in
      sameSurname(word, surname)
        || (word.hasSuffix(surname) && particles.contains(String(word.dropLast(surname.count))))
    }
  }

  /// What comes before a surname and is sometimes written into it.
  private static let particles: Set<String> = [
    "le", "la", "de", "du", "di", "da", "del", "des", "van", "von", "st",
  ]
}

extension Character {
  /// Written in Latin letters (accents included): "Rêves", not "ポートレイト".
  var isLatin: Bool {
    unicodeScalars.allSatisfy { $0.value <= 0x024F || (0x1E00...0x1EFF).contains($0.value) }
  }
}

extension String {
  /// Every letter is Latin (accents included): "Rêves", not "Война и мир". Text without letters
  /// counts as Latin.
  var isLatin: Bool { allSatisfy { !$0.isLetter || $0.isLatin } }

  /// Nothing but spaces and line breaks: an answer left blank.
  var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
