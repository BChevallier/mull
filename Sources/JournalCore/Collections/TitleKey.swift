import Foundation

/// How titles compare across sources: case, accents, punctuation and a leading article don't
/// count ("The Brothers Karamazov" is "brothers karamazov"), and a series prefix can be dropped
/// ("Mistborn: The Well of Ascension" is also "The Well of Ascension"). Open Library's "New New
/// Thing, The" is "new new thing" too.
enum TitleKey {
  private static let keys = Memo<String, String>()

  static func of(_ title: String) -> String {
    keys.value(title, key)
  }

  private static func key(_ title: String) -> String {
    let title = title.replacing(/,\s*(?i:the|a|an)\s*$/, with: "")
    var words = TextMatch.words(TextMatch.normalised(title)).map(modernRussian)
    if let first = words.first, ["the", "a", "an"].contains(first), words.count > 1 {
      words.removeFirst()
    }
    return words.joined(separator: " ")
  }

  /// Russian in its pre-1918 spelling, as Open Library lists many classics ("Записки изъ
  /// подполья"), written the modern way: no hard sign ending a word, and the dropped letters
  /// replaced by the ones that took over.
  private static func modernRussian(_ word: String) -> String {
    var word = String(word.map { ["ѣ": "е", "і": "и", "ѳ": "ф", "ѵ": "и"][$0] ?? $0 })
    if word.count > 1, word.hasSuffix("ъ") { word.removeLast() }
    return word
  }

  /// Two keys a few letters apart, at most one per eight letters: another word form
  /// ("keepers of the lost cities") but not a part of the name ("lost cities"). Short names
  /// must match exactly.
  static func isNear(_ key: String, _ typed: String) -> Bool {
    let allowed = typed.count / 8
    guard allowed > 0, abs(key.count - typed.count) <= allowed else { return key == typed }
    return TextMatch.editDistance(key, typed) <= allowed
  }

  /// The title's key, plus the part after a "Series: " prefix and before a "(Series 2)" suffix.
  static func variants(_ title: String) -> Set<String> {
    let bare = title.replacing(/\s*[\(\[][^\)\]]*[\)\]]/, with: "")
    var keys: Set<String> = [of(title), of(bare)]
    if let colon = bare.range(of: ": ") {
      keys.insert(of(String(bare[colon.upperBound...])))
    }
    keys.remove("")
    return keys
  }
}
