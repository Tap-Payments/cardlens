// The card number, from the digit boxes a card-trained model found in one
// frame (CardDigitModel, when CardlensCameraView.detectsDigits is on).
//
// The Swift port of cardlens-core's digits.ts, rule for rule, like Android's
// CardDigits.kt; its tests are ported in CardDigitsTests. The model hands over
// every digit it is at least 50% sure of — raw, so the same printed digit
// usually comes back several times from neighbouring boxes. Three steps make a
// number of them, from Stripe's SSDOcr.kt / SSD.kt (stripe-android v21.29.2):
//
//   suppressOverlaps   one box per printed digit
//   orderDigits        reading order: one row, or the 4 × 4 "quick read" block
//   readCardDigits     the digits joined, kept only if they are a card number
//
// Like the text reader, a single frame is not trusted: the result is one vote
// in the scan's tally.

import Foundation

/// One candidate digit. Coordinates are 0–1 of the card image, top-left origin.
struct DigitBox: Equatable {
  let digit: Int
  let confidence: Float
  let left: Float
  let top: Float
  let right: Float
  let bottom: Float
}

/// Boxes of the same digit overlapping this much are one digit.
let digitOverlap: Float = 0.5
/// The most boxes of one digit a card can hold: Stripe's limit.
let digitLimit = 20
/// Only the strongest this many boxes of a digit are looked at.
private let digitCandidates = 200
/// A row this much further from the median than a digit is tall is not the number's row.
let verticalSpread: Float = 2
/// A quick-read card prints 16 digits as four rows of four.
let quickReadDigits = 16
private let quickReadRow = 4

private extension DigitBox {
  var width: Float { max(0, min(right - left, 1000)) }
  var height: Float { max(0, min(bottom - top, 1000)) }
  var centerX: Float { (left + right) / 2 }
  var centerY: Float { (top + bottom) / 2 }
}

private func overlap(_ a: DigitBox, _ b: DigitBox) -> Float {
  let shared = DigitBox(
    digit: a.digit,
    confidence: a.confidence,
    left: max(a.left, b.left),
    top: max(a.top, b.top),
    right: min(a.right, b.right),
    bottom: min(a.bottom, b.bottom)
  )
  let sharedArea = shared.width * shared.height
  return sharedArea / (a.width * a.height + b.width * b.height - sharedArea + 1e-5)
}

/// One box per printed digit: for each digit, the strongest box wins and every
/// box of the same digit overlapping it by `digitOverlap` or more is dropped.
/// Boxes of DIFFERENT digits never suppress each other — that is the model
/// hesitating between two digits, and the stronger read is left to layout and
/// Luhn.
func suppressOverlaps(_ boxes: [DigitBox]) -> [DigitBox] {
  var kept: [DigitBox] = []
  for digit in 0...9 {
    var remaining = Array(
      boxes
        .filter { $0.digit == digit }
        .sorted { $0.confidence > $1.confidence }
        .prefix(digitCandidates)
    )
    var picked = 0
    while !remaining.isEmpty && picked < digitLimit {
      let best = remaining.removeFirst()
      kept.append(best)
      picked += 1
      remaining.removeAll { overlap(best, $0) >= digitOverlap }
    }
  }
  return kept
}

/// JavaScript's median here: the upper middle of an even count.
private func median(_ values: [Float]) -> Float {
  values.sorted()[values.count / 2]
}

/// The digits in reading order.
///
/// Most cards print the number on one row: left to right, dropping anything
/// more than a digit's height off the row's median line (the expiry, the
/// valid-from date, a stray digit of the name).
///
/// A "quick read" card prints its 16 digits as a 4 × 4 block. Exactly 16
/// digits spread well beyond one row, whose rows stack rather than sit side by
/// side, are read row by row.
func orderDigits(_ boxes: [DigitBox]) -> [DigitBox] {
  guard !boxes.isEmpty else { return [] }

  let middle = median(boxes.map(\.centerY))
  let digitHeight = median(boxes.map(\.height))
  let spread = boxes.reduce(Float(0)) { $0 + abs($1.centerY - middle) }

  if spread > verticalSpread * digitHeight && boxes.count == quickReadDigits {
    let byRow = boxes.sorted { $0.centerY < $1.centerY }
    let rows = stride(from: 0, to: byRow.count, by: quickReadRow).map { start in
      byRow[start..<min(start + quickReadRow, byRow.count)].sorted { $0.left < $1.left }
    }
    let first = rows[0]
    let second = rows[1]
    let stacked = second[0].centerX < first[first.count - 1].centerX
      && second[second.count - 1].centerX > first[0].centerX
    if stacked { return rows.flatMap { $0 } }
  }

  return boxes
    .sorted { $0.left < $1.left }
    .filter { abs($0.centerY - middle) <= digitHeight }
}

/// The card number in one frame's digit boxes, or nil when they do not make one.
func readCardDigits(_ boxes: [DigitBox]) -> String? {
  let number = orderDigits(suppressOverlaps(boxes)).map { String($0.digit) }.joined()
  guard (panMinDigits...panMaxDigits).contains(number.count) else { return nil }
  return isLuhnValid(number) ? number : nil
}
