// CardText.swift and CardTally.swift against packages/core/fixtures/scan.json.

import XCTest

@testable import CardlensKit

final class ScanTests: XCTestCase {
  private var fixtures: JSON = [:]

  override func setUpWithError() throws {
    fixtures = try Fixtures.load("scan")
  }

  func testConstants() throws {
    let constants = try XCTUnwrap(fixtures["constants"] as? [String: Int])
    XCTAssertEqual(constants["numberVotes"], numberVotes)
    XCTAssertEqual(constants["fieldVotes"], fieldVotes)
    XCTAssertEqual(constants["graceFrames"], graceFrames)
    XCTAssertEqual(constants["groupVotes"], groupVotes)
    XCTAssertEqual(constants["expiryMaxYears"], expiryMaxYears)
  }

  func testReadCardText() throws {
    for item in try cases(fixtures, "readCardText") {
      let name = item["name"] as! String
      let lines = item["lines"] as! [String]
      assertRead(readCardText(lines), item["expected"] as! JSON, exact: item["exact"] as? Bool ?? false, name)
    }
  }

  func testWithDetectedNumber() throws {
    for item in try cases(fixtures, "withDetectedNumber") {
      let name = item["name"] as! String
      let read = withDetectedNumber(cardRead(item["read"] as! JSON), item["detected"] as? String)
      assertRead(read, item["expected"] as! JSON, exact: item["exact"] as? Bool ?? false, name)
    }
  }

  func testAssembledNumber() throws {
    for item in try cases(fixtures, "assembledNumber") {
      let name = item["name"] as! String
      // Built vote by vote, in the order the fixture lists the groups, as
      // tallyCardScan builds them.
      let groups = (item["groups"] as! [[[Any]]]).map { position in
        position.reduce(Votes()) { votes, entry in
          let group = entry[0] as! String
          let times = entry[1] as! Int
          return (0..<times).reduce(votes) { next, _ in next.voting(for: group) }
        }
      }
      XCTAssertEqual(assembledNumber(groups), item["expected"] as? String, name)
    }
  }

  func testTally() throws {
    // Local midday on the fixture's date, so it is that date whatever the time zone.
    let day = try XCTUnwrap(fixtures["today"] as? String).split(separator: "-").compactMap { Int($0) }
    let today = try XCTUnwrap(Calendar(identifier: .gregorian).date(
      from: DateComponents(year: day[0], month: day[1], day: day[2], hour: 12)
    ))
    for item in try cases(fixtures, "tally") {
      let name = item["name"] as! String
      var tally = CardScanTally()
      var last: CardRead?
      for frame in item["frames"] as! [JSON] {
        let read = (frame["lines"] as? [String]).map(readCardText) ?? cardRead(frame["read"] as! JSON)
        for _ in 0..<(frame["times"] as? Int ?? 1) { tally = tallyCardScan(tally, read, today: today) }
        last = read
      }

      if let settled = item["settled"] {
        let expected = (settled as? JSON).map {
          ScannedCard(number: $0["number"] as! String, expiry: $0["expiry"] as? String, holderName: $0["holderName"] as? String)
        }
        XCTAssertEqual(settledCardScan(tally), expected, "\(name): settled")
      }
      if let phase = item["phase"] as? String {
        XCTAssertEqual("\(cardScanPhase(tally, last))", phase, "\(name): phase")
      }
      if let votes = item["numberVotes"] as? [String: Int] {
        XCTAssertEqual(tally.number.counts, votes, "\(name): numberVotes")
      }
    }
  }
}
