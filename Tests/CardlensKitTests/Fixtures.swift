// Reads cardlens-core's test cases (packages/core/fixtures/*.json), the same
// files its TypeScript tests read, so the Swift port is held to the same
// answers as the original.
//
// Read from the source tree by path, not bundled as a resource: a resource
// must sit inside the test target's folder, and the fixtures belong to
// cardlens-core. A simulator can read the Mac's files, so the path works there.

import Foundation
import XCTest

@testable import CardlensKit

typealias JSON = [String: Any]

enum Fixtures {
  static func load(_ name: String) throws -> JSON {
    let root = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent() // CardlensKitTests
      .deletingLastPathComponent() // Tests
      .deletingLastPathComponent() // the repository
    let url = root.appendingPathComponent("packages/core/fixtures/\(name).json")
    let data = try Data(contentsOf: url)
    return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? JSON)
  }
}

/// A list of cases from a fixture file, each a JSON object.
func cases(_ fixtures: JSON, _ key: String) throws -> [JSON] {
  try XCTUnwrap(fixtures[key] as? [JSON], "no \(key) cases")
}

/// A CardRead from the fixtures' JSON, where a missing or null field is absent.
func cardRead(_ json: JSON) -> CardRead {
  var read = CardRead()
  read.number = json["number"] as? String
  read.expiry = json["expiry"] as? String
  read.holderName = json["holderName"] as? String
  read.seesCard = json["seesCard"] as? Bool ?? false
  read.numberGroups = (json["numberGroups"] as? [Any]).map { $0.map { $0 as? String } }
  return read
}

/// Checks a read against a fixture's expectation. A key set to null must be
/// absent; a key left out is not checked, unless `exact` is true.
func assertRead(
  _ read: CardRead, _ expected: JSON, exact: Bool, _ name: String,
  file: StaticString = #filePath, line: UInt = #line
) {
  let keys = exact ? ["number", "expiry", "holderName", "seesCard", "numberGroups"] : Array(expected.keys)
  let want = cardRead(expected)
  for key in keys {
    switch key {
    case "number": XCTAssertEqual(read.number, want.number, "\(name): number", file: file, line: line)
    case "expiry": XCTAssertEqual(read.expiry, want.expiry, "\(name): expiry", file: file, line: line)
    case "holderName": XCTAssertEqual(read.holderName, want.holderName, "\(name): holderName", file: file, line: line)
    case "seesCard": XCTAssertEqual(read.seesCard, want.seesCard, "\(name): seesCard", file: file, line: line)
    case "numberGroups": XCTAssertEqual(read.numberGroups, want.numberGroups, "\(name): numberGroups", file: file, line: line)
    default: XCTFail("\(name): unknown key \(key)", file: file, line: line)
    }
  }
}
