// Card.swift against packages/core/fixtures/card.json.

import XCTest

@testable import CardlensKit

final class CardTests: XCTestCase {
  private var fixtures: JSON = [:]

  override func setUpWithError() throws {
    fixtures = try Fixtures.load("card")
  }

  func testFormatCardNumber() throws {
    for item in try cases(fixtures, "formatCardNumber") {
      let name = item["name"] as! String
      XCTAssertEqual(formatCardNumber(item["input"] as! String), item["expected"] as? String, name)
    }
  }

  func testDetectCardBrand() throws {
    for item in try cases(fixtures, "detectCardBrand") {
      let name = item["name"] as! String
      XCTAssertEqual(detectCardBrand(item["input"] as! String).rawValue, item["expected"] as? String, name)
    }
  }

  func testIsLuhnValid() throws {
    for item in try cases(fixtures, "isLuhnValid") {
      let name = item["name"] as! String
      XCTAssertEqual(isLuhnValid(item["input"] as! String), item["expected"] as? Bool, name)
    }
  }
}
