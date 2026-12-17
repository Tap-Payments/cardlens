// CardDigits.swift, against the same cases as cardlens-core's digits.test.ts.

import XCTest

@testable import CardlensKit

private let visa = "4242424242424242"
private let amex = "378282246310005"

private let digitWidth: Float = 0.04
private let digitHeight: Float = 0.06

/// A digit box at a position, one row of a card.
private func box(_ digit: Int, _ left: Float, top: Float = 0.5, confidence: Float = 0.9) -> DigitBox {
  DigitBox(
    digit: digit, confidence: confidence,
    left: left, top: top, right: left + digitWidth, bottom: top + digitHeight
  )
}

/// A number printed on one row, left to right.
private func row(_ number: String, top: Float = 0.5) -> [DigitBox] {
  number.enumerated().map { i, digit in box(digit.wholeNumberValue!, 0.05 + Float(i) * 0.05, top: top) }
}

/// The same number as a 4 × 4 quick-read block.
private func quickRead(_ number: String) -> [DigitBox] {
  number.enumerated().map { i, digit in
    box(digit.wholeNumberValue!, 0.3 + Float(i % 4) * 0.05, top: 0.1 + Float(i / 4) * 0.15)
  }
}

private func digits(_ boxes: [DigitBox]) -> String {
  boxes.map { String($0.digit) }.joined()
}

final class SuppressOverlapsTests: XCTestCase {
  func testKeepsOneBoxWhereTheSameDigitCameBackAlmostOnTopOfItself() {
    let kept = suppressOverlaps([box(4, 0.1, confidence: 0.8), box(4, 0.101, confidence: 0.95)])
    XCTAssertEqual(kept, [box(4, 0.101, confidence: 0.95)])
  }

  func testKeepsTwoBoxesOfTheSameDigitThatSitApart() {
    XCTAssertEqual(suppressOverlaps([box(4, 0.1), box(4, 0.3)]).count, 2)
  }

  func testKeepsOverlappingBoxesOfDifferentDigits() {
    XCTAssertEqual(suppressOverlaps([box(1, 0.1), box(7, 0.1)]).count, 2)
  }

  func testKeepsAtMostTheLimitOfOneDigit() {
    let many = (0..<(digitLimit + 5)).map { box(1, Float($0) * 0.05) }
    XCTAssertEqual(suppressOverlaps(many).count, digitLimit)
  }
}

final class OrderDigitsTests: XCTestCase {
  func testReadsOneRowLeftToRight() {
    XCTAssertEqual(digits(orderDigits(row(visa).reversed())), visa)
  }

  func testDropsADigitWellOffTheNumberRowLikeTheExpiry() {
    XCTAssertEqual(digits(orderDigits(row(visa) + [box(1, 0.3, top: 0.8)])), visa)
  }

  func testReadsAQuickReadBlockRowByRow() {
    XCTAssertEqual(digits(orderDigits(quickRead(visa).reversed())), visa)
  }

  func testReadsNothingFromNoBoxes() {
    XCTAssertEqual(orderDigits([]), [])
  }
}

final class ReadCardDigitsTests: XCTestCase {
  func testReadsASixteenDigitNumberOnOneRow() {
    XCTAssertEqual(readCardDigits(row(visa)), visa)
  }

  func testReadsAFifteenDigitAmexNumber() {
    XCTAssertEqual(readCardDigits(row(amex)), amex)
  }

  func testReadsAQuickReadCard() {
    XCTAssertEqual(readCardDigits(quickRead(visa)), visa)
  }

  func testReadsTheNumberOnceWhenEachDigitCameBackFromSeveralBoxes() {
    let doubled = row(visa).flatMap { b in
      [b, DigitBox(digit: b.digit, confidence: 0.6, left: b.left + 0.001, top: b.top,
                   right: b.right, bottom: b.bottom)]
    }
    XCTAssertEqual(readCardDigits(doubled), visa)
  }

  func testTurnsDownDigitsThatFailLuhn() {
    XCTAssertNil(readCardDigits(row("4242424242424241")))
  }

  func testTurnsDownARunTooShortToBeACardNumber() {
    XCTAssertNil(readCardDigits(row("424242424242")))
  }

  func testReadsNothingFromNoBoxes() {
    XCTAssertNil(readCardDigits([]))
  }
}
