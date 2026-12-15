// What a card number is: its length, its grouping, its scheme, and the Luhn
// checksum every payment card number carries. Pure functions over text.
//
// cardlens-core's card.ts, rule for rule. A change to one is a change to the
// other: the shared fixtures (packages/core/fixtures) hold both to the same
// answers.

/// ISO/IEC 7812: a PAN is 8–19 digits; every major scheme issues 13 or more.
let panMinDigits = 13
let panMaxDigits = 19

private let panGroup = 4

/// The schemes recognised from a number's leading digits. mada is not one of
/// them: it is identified by a BIN table, not a prefix.
public enum CardBrand: String {
  case visa
  case mastercard
  case amex
  case unknown
}

extension Character {
  /// 0–9 only. `isNumber` and NSRegularExpression's `\d` also take other
  /// scripts' digits, which JavaScript's `\d` does not.
  var isASCIIDigit: Bool { isASCII && ("0"..."9").contains(self) }
}

/// Only the digits, capped at the longest PAN.
func cardDigits(_ text: String) -> String {
  String(text.filter(\.isASCIIDigit).prefix(panMaxDigits))
}

/// `1234 5678 1234 5678`: groups of four, whatever the scheme. Idempotent.
func formatCardNumber(_ text: String) -> String {
  var grouped = ""
  for (index, digit) in cardDigits(text).enumerated() {
    if index > 0 && index % panGroup == 0 { grouped.append(" ") }
    grouped.append(digit)
  }
  return grouped
}

/// The scheme a number belongs to, from its leading digits, as far as they go.
func detectCardBrand(_ text: String) -> CardBrand {
  let digits = cardDigits(text)

  if digits.hasPrefix("4") { return .visa }
  if digits.hasPrefix("34") || digits.hasPrefix("37") { return .amex }
  if ["51", "52", "53", "54", "55"].contains(where: digits.hasPrefix) { return .mastercard }
  if digits.count >= 4, let prefix = Int(digits.prefix(4)), (2221...2720).contains(prefix) {
    return .mastercard
  }

  return .unknown
}

/// Luhn check, over digits only. Length is the caller's to check.
func isLuhnValid(_ digits: String) -> Bool {
  var sum = 0
  var double = false

  for character in digits.reversed() {
    guard var digit = character.wholeNumberValue else { return false }
    if double {
      digit *= 2
      if digit > 9 { digit -= 9 }
    }
    sum += digit
    double = !double
  }

  return !digits.isEmpty && sum % 10 == 0
}
