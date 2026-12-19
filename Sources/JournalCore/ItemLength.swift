import Foundation

/// A length typed by hand ("320 pages", "4,200 words").
public enum ItemLength {
  /// The first whole number in the text, thousands separators (",", ".", spaces) ignored.
  public static func number(in text: String) -> Int? {
    let digits = text.filter { !",. \u{202F}\u{00A0}".contains($0) }.prefix { $0.isNumber }
    return Int(digits)
  }
}
