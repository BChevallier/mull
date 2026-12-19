import Foundation

/// The part of the day the greeting names: morning from 5, afternoon from 12, evening from 18.
public enum DayPart: Equatable, Sendable {
  case morning, afternoon, evening

  public init(hour: Int) {
    switch hour {
    case 5..<12: self = .morning
    case 12..<18: self = .afternoon
    default: self = .evening
    }
  }
}
