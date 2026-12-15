// What one camera frame says about a card: the number, expiry and name its
// lines show, if any.
//
// cardlens-core's scan.ts ("One frame" and "Number groups"), rule for rule —
// its comments say why each rule is there. A single frame is not trusted:
// CardTally counts frames until they agree.
//
// The patterns use [0-9], never \d: NSRegularExpression's \d also takes other
// scripts' digits, which JavaScript's \d does not.

import Foundation

/// What one frame showed. Each field is nil when the frame did not show it.
struct CardRead: Equatable {
  /// Digits only, Luhn-valid.
  var number: String?
  /// `MM/YY`.
  var expiry: String?
  /// As printed — embossed names are upper case.
  var holderName: String?
  /// The frame shows text a card carries — a number, an expiry, or a run of
  /// digits too long to be anything else — whether or not a number could be
  /// made of it.
  var seesCard = false
  /// The four groups of a 4-4-4-4 number, by position, as far as this frame
  /// could place them — nil where it could not. Set only when the frame placed
  /// at least one.
  var numberGroups: [String?]?

  /// Nothing read at all (scan.ts: an object with no keys).
  var isEmpty: Bool {
    number == nil && expiry == nil && holderName == nil && !seesCard && numberGroups == nil
  }
}

// MARK: - Patterns

private func pattern(_ source: String) -> NSRegularExpression {
  // The patterns are constants: one that does not compile is a bug here.
  // swiftlint:disable:next force_try
  try! NSRegularExpression(pattern: source)
}

private extension NSRegularExpression {
  func matches(in text: String) -> [String] {
    matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
      Range($0.range, in: text).map { String(text[$0]) }
    }
  }

  func groups(in text: String) -> [[String?]] {
    matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
      (0..<match.numberOfRanges).map { index in
        Range(match.range(at: index), in: text).map { String(text[$0]) }
      }
    }
  }

  func test(_ text: String) -> Bool {
    firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
  }
}

// MARK: - Digits

/// Letters OCR reads where a card has a digit. Applied only inside a token that
/// already has a digit in it, so "VISA" stays "VISA" while "4O12" becomes 4012.
private let digitLookalikes: [Character: Character] = [
  "O": "0", "o": "0", "Q": "0", "D": "0", "U": "0",
  "I": "1", "l": "1", "i": "1", "|": "1",
  "Z": "2", "z": "2",
  // An embossed 2's flat top and tight loop, as ML Kit sees it on a Redmi 8.
  "P": "2",
  "A": "4",
  "S": "5", "s": "5",
  "b": "6", "G": "6",
  "T": "7",
  "B": "8",
  "g": "9", "q": "9",
]

private let lookalikeToken = pattern(#"^[0-9/.\-OoQDUIli|ZzPASsbGTBgq]+$"#)
private let whitespaceRun = pattern(#"\s+"#)

/// One line with lookalike letters turned back into digits where they sit among digits.
private func normaliseDigits(_ line: String) -> String {
  // Split on whitespace keeping the whitespace, as `split(/(\s+)/)` does.
  var result = ""
  var tokenStart = line.startIndex
  for gap in whitespaceRun.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
    guard let range = Range(gap.range, in: line) else { continue }
    result += normaliseToken(String(line[tokenStart..<range.lowerBound]))
    result += line[range]
    tokenStart = range.upperBound
  }
  result += normaliseToken(String(line[tokenStart...]))
  return result
}

private func normaliseToken(_ token: String) -> String {
  guard token.contains(where: \.isASCIIDigit), lookalikeToken.test(token) else { return token }
  return String(token.map { digitLookalikes[$0] ?? $0 })
}

/// A line that is nothing but digits and the gaps between their groups.
private let digitGroups = pattern(#"^[0-9 .-]+$"#)
/// A run of digit groups, and the gap between two groups.
private let digitRun = pattern(#"[0-9](?:[ .-]*[0-9])*"#)
private let groupGap = pattern(#"[ .-]+"#)

/// `run.split(GROUP_GAP)`. A run starts and ends with a digit, so no piece is empty.
private func splitGroups(_ run: String) -> [String] {
  var groups: [String] = []
  var start = run.startIndex
  for gap in groupGap.matches(in: run, range: NSRange(run.startIndex..., in: run)) {
    guard let range = Range(gap.range, in: run) else { continue }
    groups.append(String(run[start..<range.lowerBound]))
    start = range.upperBound
  }
  groups.append(String(run[start...]))
  return groups
}

private func digitsOnly(_ text: String) -> String {
  text.filter(\.isASCIIDigit)
}

// MARK: - Number

private func numberCandidates(_ lines: [String]) -> [String] {
  var candidates: [String] = []

  // Within a line: every run of digit groups, and every contiguous slice of
  // its groups.
  for line in lines {
    for run in digitRun.matches(in: line) {
      let groups = splitGroups(run)
      for start in groups.indices {
        var digits = ""
        for end in start..<groups.count {
          digits += groups[end]
          if digits.count > panMaxDigits { break }
          candidates.append(digits)
        }
      }
    }
  }

  // Across lines: consecutive all-digit lines joined, at every length the
  // join passes through.
  for start in lines.indices {
    var digits = ""
    var end = start
    while end < lines.count && digitGroups.test(lines[end]) {
      digits += digitsOnly(lines[end])
      if digits.count > panMaxDigits { break }
      if end > start { candidates.append(digits) }
      end += 1
    }
  }

  return candidates.filter {
    $0.count >= panMinDigits && $0.count <= panMaxDigits && isLuhnValid($0)
  }
}

/// The card number. A candidate whose prefix belongs to a scheme beats one that
/// belongs to none.
private func readNumber(_ lines: [String]) -> String? {
  let candidates = numberCandidates(lines)
  return candidates.first { detectCardBrand($0) != .unknown } ?? candidates.first
}

// MARK: - Expiry

/// MM/YY or MM/20YY, with a slash or a dash, not glued to other digits.
private let expiry = pattern(#"(?:^|[^0-9])(0[1-9]|1[0-2]) ?[/-] ?(20[0-9]{2}|[0-9]{2})(?![0-9])"#)

/// The expiry: the later date, when a card prints two.
private func readExpiry(_ lines: [String]) -> String? {
  var latest: (month: Int, year: Int)?
  for line in lines {
    for match in expiry.groups(in: line) {
      guard let monthText = match[1], let yearText = match[2],
            let month = Int(monthText), let year = Int(yearText.suffix(2))
      else { continue }
      if latest == nil || year * 12 + month > latest!.year * 12 + latest!.month {
        latest = (month, year)
      }
    }
  }
  guard let latest else { return nil }
  return String(format: "%02d/%02d", latest.month, latest.year)
}

// MARK: - Name

/// Words printed on cards that are never a cardholder's name. Upper case,
/// compared per word.
private let notAName: Set<String> = [
  "AMERICAN", "AMEX", "AUTHORIZED", "BANK", "BLACK", "BUSINESS", "CARD", "CARDHOLDER",
  "CASHBACK", "CLASSIC", "CONTACTLESS", "CORPORATE", "CREDIT", "CUSTOMER", "DATE", "DEBIT",
  "ELECTRONIC", "ELITE", "EXP", "EXPIRES", "EXPIRY", "EXPRESS", "FROM", "GOLD", "GOOD",
  "INFINITE", "INTERNATIONAL", "MADA", "MAESTRO", "MASTERCARD", "MEMBER", "MONTH", "ONLY",
  "PLATINUM", "PREMIER", "PREMIUM", "PREPAID", "REWARDS", "SERVICE", "SIGNATURE", "SINCE",
  "SILVER", "THRU", "THROUGH", "TITANIUM", "UNTIL", "USE", "VALID", "VISA", "WORLD", "YEAR",
]

/// ISO/IEC 7813 caps the name on the track at 26 characters; embossing follows it.
private let nameMaxLength = 26
private let nameMinLength = 4
private let nameMinWords = 2
private let nameMaxWords = 4

private let nameShape = pattern(#"^[A-Z][A-Z.'\- ]*$"#)
private let nameMarks = pattern(#"[.'-]"#)

/// `line.trim().replace(/\s+/g, ' ')`.
private func collapsed(_ line: String) -> String {
  let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
  return whitespaceRun.stringByReplacingMatches(
    in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed), withTemplate: " "
  )
}

private func isNameLine(_ line: String) -> Bool {
  let trimmed = collapsed(line)
  guard trimmed.count >= nameMinLength, trimmed.count <= nameMaxLength else { return false }
  guard nameShape.test(trimmed) else { return false }
  let words = trimmed.components(separatedBy: " ")
  guard words.count >= nameMinWords, words.count <= nameMaxWords else { return false }
  return words.allSatisfy { word in
    let bare = nameMarks.stringByReplacingMatches(
      in: word, range: NSRange(word.startIndex..., in: word), withTemplate: ""
    )
    return !notAName.contains(bare)
  }
}

/// The cardholder's name: the LAST line that looks like one.
private func readHolderName(_ lines: [String]) -> String? {
  lines.last(where: isNameLine).map(collapsed)
}

/// Digits in one run that make a line look like part of a card number.
let cardDigitRun = 8

private func hasCardDigitRun(_ line: String) -> Bool {
  digitRun.matches(in: line).contains { digitsOnly($0).count >= cardDigitRun }
}

// MARK: - Number groups

/// A 4-4-4-4 number has this many groups.
let numberGroupCount = 4
private let groupDigits = 4
/// The digits a line may carry and still be a 16-digit number with a digit or so lost or doubled.
private let groupedMinDigits = 12
private let groupedMaxDigits = 18

/// The groups of a 16-digit number one line shows, placed by position.
private func readNumberGroups(_ lines: [String]) -> [String?]? {
  for line in lines {
    for run in digitRun.matches(in: line) {
      let digitCount = digitsOnly(run).count
      if digitCount < groupedMinDigits || digitCount > groupedMaxDigits { continue }
      if let placed = placeGroups(splitGroups(run)) { return placed }
    }
  }
  return nil
}

/// The size, in groups, a run of digits most likely stands for. JavaScript's
/// Math.round, which `.rounded()` matches for positive numbers.
private func span(_ group: String) -> Int {
  max(1, Int((Double(group.count) / Double(groupDigits)).rounded()))
}

private func slice(_ text: String, _ start: Int, _ end: Int) -> String {
  let characters = Array(text)
  let lower = min(start, characters.count)
  let upper = min(end, characters.count)
  return lower < upper ? String(characters[lower..<upper]) : ""
}

private func placeGroups(_ groups: [String]) -> [String?]? {
  var placed = [String?](repeating: nil, count: numberGroupCount)
  let first = groups[0]
  let last = groups[groups.count - 1]

  if groups.count == 1 {
    if first.count == groupDigits * numberGroupCount {
      return (0..<numberGroupCount).map { slice(first, $0 * groupDigits, ($0 + 1) * groupDigits) }
    }
    placed[0] = String(first.prefix(groupDigits))
    placed[numberGroupCount - 1] = String(first.suffix(groupDigits))
    return placed
  }

  // The line must start where the number does.
  if first.count % groupDigits != 0 { return nil }

  var position = 0
  for group in groups.dropLast() {
    if group.count % groupDigits == 0 {
      for start in stride(from: 0, to: group.count, by: groupDigits) {
        if position < numberGroupCount { placed[position] = slice(group, start, start + groupDigits) }
        position += 1
      }
    } else {
      position += span(group)
    }
  }

  let remaining = numberGroupCount - position
  if remaining < 1 || remaining != span(last) { return nil }

  if last.count == groupDigits * remaining {
    for index in 0..<remaining {
      placed[position + index] = slice(last, index * groupDigits, (index + 1) * groupDigits)
    }
  } else if remaining >= 2 && last.count > groupDigits {
    placed[position] = String(last.prefix(groupDigits))
    placed[numberGroupCount - 1] = String(last.suffix(groupDigits))
  }

  return placed.contains { $0 != nil } ? placed : nil
}

// MARK: - One frame

/// Everything one frame's lines say about a card.
func readCardText(_ lines: [String]) -> CardRead {
  let normalised = lines.map(normaliseDigits)
  var read = CardRead()

  read.number = readNumber(normalised)
  read.expiry = readExpiry(normalised)
  // Names are read from the lines as they came: the lookalike pass only ever
  // touches tokens with a digit in them, but a name never needs it.
  read.holderName = readHolderName(lines)
  read.numberGroups = readNumberGroups(normalised)

  // A name alone does not count: any two upper-case words pass for one.
  if read.number != nil || read.expiry != nil || normalised.contains(where: hasCardDigitRun) {
    read.seesCard = true
  }
  return read
}

/// A frame's read with the number the card digit model found in the same
/// frame, when it found one. The model's number wins over the text reader's;
/// either way it is one frame's vote.
func withDetectedNumber(_ read: CardRead, _ detected: String?) -> CardRead {
  guard let detected else { return read }
  var withNumber = read
  withNumber.number = detected
  withNumber.seesCard = true
  return withNumber
}
