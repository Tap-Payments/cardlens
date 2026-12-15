// Frames → votes, and when enough frames agree.
//
// cardlens-core's scan.ts ("Many frames"), rule for rule — its comments say
// why each number is what it is. A single frame is not trusted: OCR misreads a
// digit, a glare hides one, a frame catches the card half in view. A value has
// to come back the same several times before it is used.

/// Votes for each value read, in the order a JavaScript object lists its keys:
/// scan.ts keeps votes in one, and its "first seen wins a tie" is that order.
/// Keys that look like array indexes ("4242", not "0283" or a card number
/// past 2³² − 2) come first, smallest first; every other key follows in the
/// order it was first seen. Kept the same here, or a tie between two groups
/// would settle differently on iOS than in a React Native app.
struct Votes: Equatable {
  private(set) var counts: [String: Int] = [:]
  private var firstSeen: [String] = []

  var isEmpty: Bool { counts.isEmpty }

  func voting(for value: String?) -> Votes {
    guard let value else { return self }
    var next = self
    if next.counts[value] == nil { next.firstSeen.append(value) }
    next.counts[value, default: 0] += 1
    return next
  }

  /// The value with the most votes, if it has at least `needed`. First seen
  /// wins a tie.
  func leader(needing needed: Int) -> String? {
    var best: String?
    for value in Self.javaScriptKeyOrder(firstSeen) {
      let count = counts[value] ?? 0
      if count >= needed && (best == nil || count > counts[best!]!) { best = value }
    }
    return best
  }

  private static func javaScriptKeyOrder(_ keys: [String]) -> [String] {
    let indexes = keys.compactMap { key in arrayIndex(key).map { (key, $0) } }
      .sorted { $0.1 < $1.1 }
      .map(\.0)
    let others = keys.filter { arrayIndex($0) == nil }
    return indexes + others
  }

  /// The number a key stands for when JavaScript treats it as an array index:
  /// digits only, no leading zero (bar "0" itself), below 2³² − 1.
  private static func arrayIndex(_ key: String) -> UInt64? {
    guard !key.isEmpty, key.count <= 10, key.allSatisfy(\.isASCIIDigit),
          key == "0" || !key.hasPrefix("0"),
          let value = UInt64(key), value < 4_294_967_295
    else { return nil }
    return value
  }
}

struct CardScanTally: Equatable {
  var number = Votes()
  var expiry = Votes()
  var holderName = Votes()
  var numberGroups = [Votes](repeating: Votes(), count: numberGroupCount)
  var framesSinceNumber: Int?
}

/// Times the same number must be read before it is believed.
let numberVotes = 3
/// Times the same expiry or name must be read.
let fieldVotes = 2
/// Frames to keep looking for the expiry and the name once the number is in,
/// about two seconds at the scanner's rate.
let graceFrames = 8
/// Times a group must be read at its position before it is used to assemble a number.
let groupVotes = 2

/// The number the group votes make, once every position has a leader and the
/// joined digits pass Luhn and belong to a scheme; otherwise nil.
func assembledNumber(_ groups: [Votes]) -> String? {
  let leaders = groups.map { $0.leader(needing: groupVotes) }
  guard leaders.allSatisfy({ $0 != nil }) else { return nil }
  let digits = leaders.compactMap { $0 }.joined()
  return isLuhnValid(digits) && detectCardBrand(digits) != .unknown ? digits : nil
}

/// One more frame's read, counted.
func tallyCardScan(_ tally: CardScanTally, _ read: CardRead) -> CardScanTally {
  let numberGroups = tally.numberGroups.enumerated().map { position, votes in
    votes.voting(for: read.numberGroups?[position] ?? nil)
  }
  // A frame that read no whole number but shows the card votes for the number
  // its groups and the earlier frames' have assembled.
  let assembled = read.number == nil && read.seesCard ? assembledNumber(numberGroups) : nil
  let number = tally.number.voting(for: read.number ?? assembled)
  let numberSettled = number.leader(needing: numberVotes) != nil

  return CardScanTally(
    number: number,
    expiry: tally.expiry.voting(for: read.expiry),
    holderName: tally.holderName.voting(for: read.holderName),
    numberGroups: numberGroups,
    framesSinceNumber: !numberSettled ? nil : tally.framesSinceNumber.map { $0 + 1 } ?? 0
  )
}

/// The card, once the scan can stop; nil while it should keep looking. Never
/// without the number.
func settledCardScan(_ tally: CardScanTally) -> ScannedCard? {
  guard let number = tally.number.leader(needing: numberVotes),
        let framesSinceNumber = tally.framesSinceNumber
  else { return nil }

  let expiry = tally.expiry.leader(needing: fieldVotes)
  let holderName = tally.holderName.leader(needing: fieldVotes)
  let complete = expiry != nil && holderName != nil
  if !complete && framesSinceNumber < graceFrames { return nil }

  return ScannedCard(number: formatCardNumber(cardDigits(number)), expiry: expiry, holderName: holderName)
}

/// How far the scan has got, for the screen to show.
func cardScanPhase(_ tally: CardScanTally, _ read: CardRead?) -> CardScanner.Phase {
  guard let read, !read.isEmpty else { return .searching }
  if !tally.number.isEmpty { return .reading }
  return read.seesCard ? .analysing : .searching
}
