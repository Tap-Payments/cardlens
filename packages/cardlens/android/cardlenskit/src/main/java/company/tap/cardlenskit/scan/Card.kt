// What a card number is: its length, its grouping, its scheme, and the Luhn
// checksum every payment card number carries. Pure functions over text.
//
// cardlens-core's card.ts, rule for rule, as CardlensKit's Card.swift is. A
// change to one is a change to all three: the shared fixtures
// (packages/core/fixtures) hold them to the same answers.

package company.tap.cardlenskit.scan

/** ISO/IEC 7812: a PAN is 8–19 digits; every major scheme issues 13 or more. */
internal const val PAN_MIN_DIGITS = 13
internal const val PAN_MAX_DIGITS = 19

private const val PAN_GROUP = 4

/**
 * The schemes recognised from a number's leading digits. mada is not one of
 * them: it is identified by a BIN table, not a prefix.
 */
enum class CardBrand {
  VISA,
  MASTERCARD,
  AMEX,
  UNKNOWN,
}

/** 0–9 only. `Char.isDigit()` also takes other scripts' digits, which JavaScript's `\d` does not. */
internal fun Char.isAsciiDigit(): Boolean = this in '0'..'9'

/** Only the digits, capped at the longest PAN. */
internal fun cardDigits(text: String): String = text.filter { it.isAsciiDigit() }.take(PAN_MAX_DIGITS)

/** `1234 5678 1234 5678`: groups of four, whatever the scheme. Idempotent. */
internal fun formatCardNumber(text: String): String {
  val grouped = StringBuilder()
  cardDigits(text).forEachIndexed { index, digit ->
    if (index > 0 && index % PAN_GROUP == 0) grouped.append(' ')
    grouped.append(digit)
  }
  return grouped.toString()
}

private val MASTERCARD_PREFIXES = listOf("51", "52", "53", "54", "55")

/** The scheme a number belongs to, from its leading digits, as far as they go. */
internal fun detectCardBrand(text: String): CardBrand {
  val digits = cardDigits(text)

  if (digits.startsWith("4")) return CardBrand.VISA
  if (digits.startsWith("34") || digits.startsWith("37")) return CardBrand.AMEX
  if (MASTERCARD_PREFIXES.any { digits.startsWith(it) }) return CardBrand.MASTERCARD
  if (digits.length >= 4 && digits.take(4).toInt() in 2221..2720) return CardBrand.MASTERCARD

  return CardBrand.UNKNOWN
}

/** Luhn check, over digits only. Length is the caller's to check. */
internal fun isLuhnValid(digits: String): Boolean {
  var sum = 0
  var double = false

  for (character in digits.reversed()) {
    if (!character.isAsciiDigit()) return false
    var digit = character - '0'
    if (double) {
      digit *= 2
      if (digit > 9) digit -= 9
    }
    sum += digit
    double = !double
  }

  return digits.isNotEmpty() && sum % 10 == 0
}
