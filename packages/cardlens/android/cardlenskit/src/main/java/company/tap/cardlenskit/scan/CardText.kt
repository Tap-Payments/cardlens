// What one camera frame says about a card: the number, expiry and name its
// lines show, if any.
//
// cardlens-core's scan.ts ("One frame" and "Number groups"), rule for rule, as
// CardlensKit's CardText.swift is — scan.ts's comments say why each rule is
// there. A single frame is not trusted: CardTally counts frames until they
// agree.
//
// Two things differ from Java's defaults on purpose, so the answers match
// JavaScript's:
//
//  - The patterns use [0-9], never \d, and JS_SPACE, never \s: Java's \s is
//    ASCII whitespace only, JavaScript's is Unicode's.
//  - Numbers are formatted with Locale.ROOT: the default locale on an Arabic
//    phone would print the expiry in Arabic-Indic digits.

package company.tap.cardlenskit.scan

import java.util.Locale
import kotlin.math.max
import kotlin.math.roundToInt

/** What one frame showed. Each field is null when the frame did not show it. */
internal data class CardRead(
  /** Digits only, Luhn-valid. */
  val number: String? = null,
  /** `MM/YY`. */
  val expiry: String? = null,
  /** As printed — embossed names are upper case. */
  val holderName: String? = null,
  /**
   * The frame shows text a card carries — a number, an expiry, or a run of
   * digits too long to be anything else — whether or not a number could be
   * made of it.
   */
  val seesCard: Boolean = false,
  /**
   * The four groups of a 4-4-4-4 number, by position, as far as this frame
   * could place them — null where it could not. Set only when the frame placed
   * at least one.
   */
  val numberGroups: List<String?>? = null,
) {
  /** Nothing read at all (scan.ts: an object with no keys). */
  val isEmpty: Boolean
    get() = number == null && expiry == null && holderName == null && !seesCard && numberGroups == null
}

// ---- Patterns

/** JavaScript's \s: its whitespace and line terminators, as a character class body. */
// Escapes the regex engine reads, kept as text so no invisible character sits in this file.
private const val JS_SPACE = "\\t\\n\\x0B\\f\\r \\u00A0\\u1680\\u2000-\\u200A\\u2028\\u2029\\u202F\\u205F\\u3000\\uFEFF"

private val jsSpace = Regex("[$JS_SPACE]")

/** JavaScript's `trim()`: the same whitespace as its \s. */
private fun jsTrim(text: String): String = text.trim { jsSpace.matches(it.toString()) }

/** Every match, as text (scan.ts: `line.match(/…/g)`). */
private fun Regex.matchesIn(text: String): List<String> = findAll(text).map { it.value }.toList()

/** Every match's groups, null where a group took no part. */
private fun Regex.groupsIn(text: String): List<List<String?>> =
  findAll(text).map { match -> match.groups.map { it?.value } }.toList()

/** JavaScript's `test`: a match anywhere. */
private fun Regex.test(text: String): Boolean = containsMatchIn(text)

// ---- Digits

/**
 * Letters OCR reads where a card has a digit. Applied only inside a token that
 * already has a digit in it, so "VISA" stays "VISA" while "4O12" becomes 4012.
 */
private val digitLookalikes: Map<Char, Char> = mapOf(
  'O' to '0', 'o' to '0', 'Q' to '0', 'D' to '0', 'U' to '0',
  'I' to '1', 'l' to '1', 'i' to '1', '|' to '1',
  'Z' to '2', 'z' to '2',
  // An embossed 2's flat top and tight loop, as ML Kit sees it on a Redmi 8.
  'P' to '2',
  'A' to '4',
  'S' to '5', 's' to '5',
  'b' to '6', 'G' to '6',
  'T' to '7',
  'B' to '8',
  'g' to '9', 'q' to '9',
)

private val lookalikeToken = Regex("""^[0-9/.\-OoQDUIli|ZzPASsbGTBgq]+$""")
private val whitespaceRun = Regex("[$JS_SPACE]+")

/** One line with lookalike letters turned back into digits where they sit among digits. */
private fun normaliseDigits(line: String): String {
  // Split on whitespace keeping the whitespace, as `split(/(\s+)/)` does.
  val result = StringBuilder()
  var tokenStart = 0
  for (gap in whitespaceRun.findAll(line)) {
    result.append(normaliseToken(line.substring(tokenStart, gap.range.first)))
    result.append(gap.value)
    tokenStart = gap.range.last + 1
  }
  result.append(normaliseToken(line.substring(tokenStart)))
  return result.toString()
}

private fun normaliseToken(token: String): String {
  if (token.none { it.isAsciiDigit() } || !lookalikeToken.test(token)) return token
  return token.map { digitLookalikes[it] ?: it }.joinToString("")
}

/** A line that is nothing but digits and the gaps between their groups. */
private val digitGroups = Regex("""^[0-9 .-]+$""")
/** A run of digit groups, and the gap between two groups. */
private val digitRun = Regex("""[0-9](?:[ .-]*[0-9])*""")
private val groupGap = Regex("""[ .-]+""")

/** `run.split(GROUP_GAP)`. A run starts and ends with a digit, so no piece is empty. */
private fun splitGroups(run: String): List<String> = run.split(groupGap)

private fun digitsOnly(text: String): String = text.filter { it.isAsciiDigit() }

// ---- Number

private fun numberCandidates(lines: List<String>): List<String> {
  val candidates = mutableListOf<String>()

  // Within a line: every run of digit groups, and every contiguous slice of
  // its groups.
  for (line in lines) {
    for (run in digitRun.matchesIn(line)) {
      val groups = splitGroups(run)
      for (start in groups.indices) {
        var digits = ""
        for (end in start until groups.size) {
          digits += groups[end]
          if (digits.length > PAN_MAX_DIGITS) break
          candidates.add(digits)
        }
      }
    }
  }

  // Across lines: consecutive all-digit lines joined, at every length the
  // join passes through.
  for (start in lines.indices) {
    var digits = ""
    var end = start
    while (end < lines.size && digitGroups.test(lines[end])) {
      digits += digitsOnly(lines[end])
      if (digits.length > PAN_MAX_DIGITS) break
      if (end > start) candidates.add(digits)
      end += 1
    }
  }

  return candidates.filter { it.length in PAN_MIN_DIGITS..PAN_MAX_DIGITS && isLuhnValid(it) }
}

/**
 * The card number. A candidate whose prefix belongs to a scheme beats one that
 * belongs to none.
 */
private fun readNumber(lines: List<String>): String? {
  val candidates = numberCandidates(lines)
  return candidates.firstOrNull { detectCardBrand(it) != CardBrand.UNKNOWN } ?: candidates.firstOrNull()
}

// ---- Expiry

/** MM/YY or MM/20YY, with a slash or a dash, not glued to other digits. */
private val expiryPattern = Regex("""(?:^|[^0-9])(0[1-9]|1[0-2]) ?[/-] ?(20[0-9]{2}|[0-9]{2})(?![0-9])""")

/** The expiry: the later date, when a card prints two. */
private fun readExpiry(lines: List<String>): String? {
  var latestMonth = 0
  var latestYear = 0
  var found = false
  for (line in lines) {
    for (match in expiryPattern.groupsIn(line)) {
      val month = match[1]?.toIntOrNull() ?: continue
      val year = match[2]?.takeLast(2)?.toIntOrNull() ?: continue
      if (!found || year * 12 + month > latestYear * 12 + latestMonth) {
        latestMonth = month
        latestYear = year
        found = true
      }
    }
  }
  if (!found) return null
  return String.format(Locale.ROOT, "%02d/%02d", latestMonth, latestYear)
}

// ---- Name

/**
 * Words printed on cards that are never a cardholder's name. Upper case,
 * compared per word.
 */
private val notAName: Set<String> = setOf(
  "AMERICAN", "AMEX", "AUTHORIZED", "BANK", "BLACK", "BUSINESS", "CARD", "CARDHOLDER",
  "CASHBACK", "CLASSIC", "CONTACTLESS", "CORPORATE", "CREDIT", "CUSTOMER", "DATE", "DEBIT",
  "ELECTRONIC", "ELITE", "EXP", "EXPIRES", "EXPIRY", "EXPRESS", "FROM", "GOLD", "GOOD",
  "INFINITE", "INTERNATIONAL", "MADA", "MAESTRO", "MASTERCARD", "MEMBER", "MONTH", "ONLY",
  "PLATINUM", "PREMIER", "PREMIUM", "PREPAID", "REWARDS", "SERVICE", "SIGNATURE", "SINCE",
  "SILVER", "THRU", "THROUGH", "TITANIUM", "UNTIL", "USE", "VALID", "VISA", "WORLD", "YEAR",
)

/** ISO/IEC 7813 caps the name on the track at 26 characters; embossing follows it. */
private const val NAME_MAX_LENGTH = 26
private const val NAME_MIN_LENGTH = 4
private const val NAME_MIN_WORDS = 2
private const val NAME_MAX_WORDS = 4

private val nameShape = Regex("""^[A-Z][A-Z.'\- ]*$""")
private val nameMarks = Regex("""[.'-]""")

/** `line.trim().replace(/\s+/g, ' ')`. */
private fun collapsed(line: String): String = whitespaceRun.replace(jsTrim(line), " ")

private fun isNameLine(line: String): Boolean {
  val trimmed = collapsed(line)
  if (trimmed.length < NAME_MIN_LENGTH || trimmed.length > NAME_MAX_LENGTH) return false
  if (!nameShape.test(trimmed)) return false
  val words = trimmed.split(" ")
  if (words.size < NAME_MIN_WORDS || words.size > NAME_MAX_WORDS) return false
  return words.all { word -> nameMarks.replace(word, "") !in notAName }
}

/** The cardholder's name: the LAST line that looks like one. */
private fun readHolderName(lines: List<String>): String? = lines.lastOrNull(::isNameLine)?.let(::collapsed)

/** Digits in one run that make a line look like part of a card number. */
internal const val CARD_DIGIT_RUN = 8

private fun hasCardDigitRun(line: String): Boolean =
  digitRun.matchesIn(line).any { digitsOnly(it).length >= CARD_DIGIT_RUN }

// ---- Number groups

/** A 4-4-4-4 number has this many groups. */
internal const val NUMBER_GROUP_COUNT = 4
private const val GROUP_DIGITS = 4
/** The digits a line may carry and still be a 16-digit number with a digit or so lost or doubled. */
private const val GROUPED_MIN_DIGITS = 12
private const val GROUPED_MAX_DIGITS = 18

/** The groups of a 16-digit number one line shows, placed by position. */
private fun readNumberGroups(lines: List<String>): List<String?>? {
  for (line in lines) {
    for (run in digitRun.matchesIn(line)) {
      val digitCount = digitsOnly(run).length
      if (digitCount < GROUPED_MIN_DIGITS || digitCount > GROUPED_MAX_DIGITS) continue
      placeGroups(splitGroups(run))?.let { return it }
    }
  }
  return null
}

/**
 * The size, in groups, a run of digits most likely stands for. JavaScript's
 * Math.round, which roundToInt matches for positive numbers (halves go up).
 */
private fun span(group: String): Int = max(1, (group.length.toDouble() / GROUP_DIGITS).roundToInt())

/** `text.slice(start, end)`: out-of-range ends are clamped, never thrown. */
private fun slice(text: String, start: Int, end: Int): String {
  val lower = minOf(start, text.length)
  val upper = minOf(end, text.length)
  return if (lower < upper) text.substring(lower, upper) else ""
}

private fun placeGroups(groups: List<String>): List<String?>? {
  val placed = arrayOfNulls<String>(NUMBER_GROUP_COUNT)
  val first = groups.first()
  val last = groups.last()

  if (groups.size == 1) {
    if (first.length == GROUP_DIGITS * NUMBER_GROUP_COUNT) {
      return (0 until NUMBER_GROUP_COUNT).map { slice(first, it * GROUP_DIGITS, (it + 1) * GROUP_DIGITS) }
    }
    placed[0] = first.take(GROUP_DIGITS)
    placed[NUMBER_GROUP_COUNT - 1] = first.takeLast(GROUP_DIGITS)
    return placed.toList()
  }

  // The line must start where the number does.
  if (first.length % GROUP_DIGITS != 0) return null

  var position = 0
  for (group in groups.dropLast(1)) {
    if (group.length % GROUP_DIGITS == 0) {
      for (start in 0 until group.length step GROUP_DIGITS) {
        if (position < NUMBER_GROUP_COUNT) placed[position] = slice(group, start, start + GROUP_DIGITS)
        position += 1
      }
    } else {
      position += span(group)
    }
  }

  val remaining = NUMBER_GROUP_COUNT - position
  if (remaining < 1 || remaining != span(last)) return null

  if (last.length == GROUP_DIGITS * remaining) {
    for (index in 0 until remaining) {
      placed[position + index] = slice(last, index * GROUP_DIGITS, (index + 1) * GROUP_DIGITS)
    }
  } else if (remaining >= 2 && last.length > GROUP_DIGITS) {
    placed[position] = last.take(GROUP_DIGITS)
    placed[NUMBER_GROUP_COUNT - 1] = last.takeLast(GROUP_DIGITS)
  }

  return if (placed.any { it != null }) placed.toList() else null
}

// ---- One frame

/** Everything one frame's lines say about a card. */
internal fun readCardText(lines: List<String>): CardRead {
  val normalised = lines.map(::normaliseDigits)

  val number = readNumber(normalised)
  val expiry = readExpiry(normalised)
  return CardRead(
    number = number,
    expiry = expiry,
    // Names are read from the lines as they came: the lookalike pass only ever
    // touches tokens with a digit in them, but a name never needs it.
    holderName = readHolderName(lines),
    // A name alone does not count: any two upper-case words pass for one.
    seesCard = number != null || expiry != null || normalised.any(::hasCardDigitRun),
    numberGroups = readNumberGroups(normalised),
  )
}

/**
 * A frame's read with the number the card digit model found in the same
 * frame, when it found one. The model's number wins over the text reader's;
 * either way it is one frame's vote.
 */
internal fun withDetectedNumber(read: CardRead, detected: String?): CardRead {
  if (detected == null) return read
  return read.copy(number = detected, seesCard = true)
}
