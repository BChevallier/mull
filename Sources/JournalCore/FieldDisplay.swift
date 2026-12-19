import Foundation

extension ReflectionField {
  /// Something is written in it, or it's an own question with a prompt (the question itself is
  /// writing). Removing a field with content takes a hold, so a stray click never loses it.
  public var hasContent: Bool {
    !answer.isBlank || (kind == .custom && !(prompt ?? "").isBlank)
  }
}

/// The grey text inside a field: a plain label by kind and, for takeaways, its position among
/// them ("Takeaway 2"). Renaming a header never changes it. The app and the Safari popover each
/// turn it into their own localized text.
public enum FieldPlaceholder: Equatable, Sendable {
  case takeaway(number: Int)
  case connection
  case review
  case note

  /// `position` counts from 0 among the fields of the same kind.
  public init(kind: FieldKind, position: Int) {
    switch kind {
    case .takeaway: self = .takeaway(number: position + 1)
    case .connection: self = .connection
    case .review: self = .review
    case .custom: self = .note
    }
  }
}
