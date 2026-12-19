import Foundation

/// What a timed reading attempt gave.
public enum ReadingTestResult: Equatable, Sendable {
  /// Words per minute, ready to use.
  case speed(Int)
  /// The check question was answered wrongly: probably skimmed.
  case wrongAnswer
  /// Outside 80–1,000 wpm: not a normal reading pace.
  case implausible
  /// "I don't know" was the answer: the time can't be checked, so no speed.
  case unsure
}

/// A short passage to time, with one question to check it was read.
public struct ReadingPassage: Identifiable, Sendable {
  public let title: String
  public let text: String
  public let question: String
  public let choices: [String]
  public let correctChoice: Int
  /// Where the text comes from, shown under it.
  public var source: String? = nil
  public var id: String { title }
  public var wordCount: Int { text.split(whereSeparator: \.isWhitespace).count }
}

/// The reading-speed calibration.
public enum ReadingTest {
  public static let slowest = 80
  public static let fastest = 1_000

  /// A speed typed by hand ("238 words per minute"): its number, if within the range a test
  /// accepts; `nil` leaves the speed as it was.
  public static func speed(typed text: String) -> Int? {
    guard let speed = ItemLength.number(in: text), (slowest...fastest).contains(speed) else {
      return nil
    }
    return speed
  }

  /// `answeredCorrectly` is `nil` for "I don't know".
  public static func score(words: Int, seconds: Double, answeredCorrectly: Bool?)
    -> ReadingTestResult
  {
    guard let answeredCorrectly else { return .unsure }
    guard seconds > 0 else { return .implausible }
    guard answeredCorrectly else { return .wrongAnswer }
    let speed = Int((Double(words) / (seconds / 60)).rounded())
    guard (slowest...fastest).contains(speed) else { return .implausible }
    return .speed(speed)
  }

  /// The end of Richard Feynman's "Personal Observations on the Reliability of the Shuttle",
  /// Appendix F of the Rogers Commission report (1986), word for word from
  /// https://www.nasa.gov/history/rogersrep/v2appf.htm. A US government
  /// publication; the source line is shown either way.
  public static let passage = ReadingPassage(
    title: "Nature cannot be fooled",
    text: [
      "If a reasonable launch schedule is to be maintained, engineering often cannot be done fast enough to keep up with the expectations of originally conservative certification criteria designed to guarantee a very safe vehicle. In these situations, subtly, and often with apparently logical arguments, the criteria are altered so that flights may still be certified in time. They therefore fly in a relatively unsafe condition, with a chance of failure of the order of a percent (it is difficult to be more accurate).",
      "Official management, on the other hand, claims to believe the probability of failure is a thousand times less. One reason for this may be an attempt to assure the government of NASA perfection and success in order to ensure the supply of funds. The other may be that they sincerely believed it to be true, demonstrating an almost incredible lack of communication between themselves and their working engineers.",
      "In any event this has had very unfortunate consequences, the most serious of which is to encourage ordinary citizens to fly in such a dangerous machine, as if it had attained the safety of an ordinary airliner. The astronauts, like test pilots, should know their risks, and we honor them for their courage. Who can doubt that McAuliffe was equally a person of great courage, who was closer to an awareness of the true risk than NASA management would have us believe?",
      "Let us make recommendations to ensure that NASA officials deal in a world of reality in understanding technological weaknesses and imperfections well enough to be actively trying to eliminate them. They must live in reality in comparing the costs and utility of the Shuttle to other methods of entering space. And they must be realistic in making contracts, in estimating costs, and the difficulty of the projects. Only realistic flight schedules should be proposed, schedules that have a reasonable chance of being met. If in this way the government would not support them, then so be it. NASA owes it to the citizens from whom it asks support to be frank, honest, and informative, so that these citizens can make the wisest decisions for the use of their limited resources.",
      "For a successful technology, reality must take precedence over public relations, for nature cannot be fooled.",
    ].joined(separator: "\n\n"),
    question: "What chance of failure does Feynman estimate for the flights?",
    choices: [
      "About a percent",
      "One in a hundred thousand, as management claimed",
      "None at all once certified",
      "About half of all flights",
    ],
    correctChoice: 0,
    source:
      "Richard P. Feynman, Appendix F, Report of the Presidential Commission on the Space Shuttle Challenger Accident (1986)"
  )

  /// NASA's cover story for the U-2 shot down over the Soviet Union on May 1, 1960: the press
  /// release of May 5, 1960, paragraphs 1 and 4–8 of page one and 2, 3 and 6 of page two,
  /// transcribed word for word from a scan of the release (a US government work). Left
  /// out: the flight-plan coordinates, the time-zone note and the "begun in 195x" paragraph
  /// (illegible in the scan), and the instrument list. One typewriter slip corrected:
  /// "typhoons, The" → "typhoons. The". On May 7 Khrushchev revealed the pilot was alive.
  public static let u2 = ReadingPassage(
    title: "A weather plane goes missing",
    text: [
      "One of NASA's U-2 Research Airplanes, in use since 1956 in a continuing program to study gust-meteorological conditions found at high altitude, has been missing since about 9 o'clock Sunday morning, (local time) when its pilot reported he was having oxygen difficulties over the Lake Van, Turkey area.",
      "About one hour after takeoff, the pilot reported difficulties with his oxygen equipment. Using emergency radio frequency, he reported he was heading for the Lake Van Beacon to get his bearings, and that he would return to Adana.",
      "As indicated above, his flight plan called for him to make a left turn at the Lake Van Beacon. His last report indicated he was attempting to receive that Beacon. It is believed he probably was on a northeasterly course, but there was no further word.",
      "An aerial search was begun soon after receipt of the last communication. The Lake Van Area is mountainous and very rugged. No evidence has been sighted of the aircraft having crashed.",
      "If the pilot continued to suffer lack of oxygen, the path of the airplane from the last reported position would be impossible to determine. If the airplane was on automatic pilot, it is likely it would have continued along its northeasterly course.",
      "The pilot, as are all pilots used on NASA's program of upper atmosphere research with the U-2 airplane, is a civilian employed by the Lockheed Aircraft Corporation, builders of the airplane.",
      "Overseas logistic support for NASA's continuing use of the U-2 is provided by air weather service units of the USAF.",
      "NASA has procured a total of 10 U-2 airplanes. The airplane was originally built as a private venture by Lockheed to serve as a \"Flying Test Bed\". It is powered by a single Pratt & Whitney J-57 turbojet engine, and can maintain flight for as long as four hours at altitudes of up to 55,000 feet.",
      "The instrumentation carried by the U-2 permits obtaining more precise information about clear air turbulence, convective clouds, wind shear, the jet stream, and such widespread weather patterns as typhoons. The airplane also has been used by NASA to obtain information about cosmic rays, and the concentration of certain elements in the atmosphere, including ozone and water vapor.",
    ].joined(separator: "\n\n"),
    question: "According to NASA, what was the missing plane doing?",
    choices: [
      "Studying weather at high altitude",
      "Photographing military sites",
      "Testing a new jet engine",
      "Searching for a lost ship",
    ],
    correctChoice: 0,
    source:
      "NASA press release on the missing U.S. plane, Washington, May 5, 1960: the cover story for the U-2 spy flight (excerpt)"
  )

  public static let passages = [passage, u2]

  /// The passage to read after `current`, so "Try again" never repeats the same text.
  public static func next(after current: ReadingPassage) -> ReadingPassage {
    let others = passages.filter { $0.title != current.title }
    return others.first ?? current
  }
}
