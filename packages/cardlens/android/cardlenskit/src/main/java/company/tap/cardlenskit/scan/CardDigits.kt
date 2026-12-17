// The card number, from the digit boxes a card-trained model found in one
// frame (CardDigitDetector, when CardlensCameraView.detectsDigits is on).
//
// The Kotlin port of cardlens-core's digits.ts, rule for rule; its tests are
// ported beside this file's (CardDigitsTest). The model hands over every digit
// it is at least 50% sure of — raw, so the same printed digit usually comes
// back several times from neighbouring boxes. Three steps make a number of
// them, from Stripe's SSDOcr.kt / SSD.kt (stripe-android v21.29.2):
//
//   suppressOverlaps   one box per printed digit
//   orderDigits        reading order: one row, or the 4 × 4 "quick read" block
//   readCardDigits     the digits joined, kept only if they are a card number
//
// Like the text reader, a single frame is not trusted: the result is one vote
// in the scan's tally.

package company.tap.cardlenskit.scan

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/** One candidate digit. Coordinates are 0–1 of the card image, top-left origin. */
internal data class DigitBox(
  val digit: Int,
  val confidence: Float,
  val left: Float,
  val top: Float,
  val right: Float,
  val bottom: Float,
)

/** Boxes of the same digit overlapping this much are one digit. */
internal const val DIGIT_OVERLAP = 0.5f
/** The most boxes of one digit a card can hold: Stripe's limit. */
internal const val DIGIT_LIMIT = 20
/** Only the strongest this many boxes of a digit are looked at. */
private const val DIGIT_CANDIDATES = 200
/** A row this much further from the median than a digit is tall is not the number's row. */
internal const val VERTICAL_SPREAD = 2f
/** A quick-read card prints 16 digits as four rows of four. */
internal const val QUICK_READ_DIGITS = 16
private const val QUICK_READ_ROW = 4

private val DigitBox.width get() = max(0f, min(right - left, 1000f))
private val DigitBox.height get() = max(0f, min(bottom - top, 1000f))
private val DigitBox.centerX get() = (left + right) / 2
private val DigitBox.centerY get() = (top + bottom) / 2

private fun overlap(a: DigitBox, b: DigitBox): Float {
  val shared = a.copy(
    left = max(a.left, b.left),
    top = max(a.top, b.top),
    right = min(a.right, b.right),
    bottom = min(a.bottom, b.bottom),
  )
  val sharedArea = shared.width * shared.height
  return sharedArea / (a.width * a.height + b.width * b.height - sharedArea + 1e-5f)
}

/**
 * One box per printed digit: for each digit, the strongest box wins and every
 * box of the same digit overlapping it by DIGIT_OVERLAP or more is dropped.
 * Boxes of DIFFERENT digits never suppress each other — that is the model
 * hesitating between two digits, and the stronger read is left to layout and
 * Luhn.
 */
internal fun suppressOverlaps(boxes: List<DigitBox>): List<DigitBox> {
  val kept = mutableListOf<DigitBox>()
  for (digit in 0..9) {
    val remaining = boxes
      .filter { it.digit == digit }
      .sortedByDescending { it.confidence }
      .take(DIGIT_CANDIDATES)
      .toMutableList()
    var picked = 0
    while (remaining.isNotEmpty() && picked < DIGIT_LIMIT) {
      val best = remaining.removeAt(0)
      kept.add(best)
      picked += 1
      remaining.removeAll { overlap(best, it) >= DIGIT_OVERLAP }
    }
  }
  return kept
}

/** JavaScript's median here: the upper middle of an even count. */
private fun median(values: List<Float>): Float = values.sorted()[values.size / 2]

/**
 * The digits in reading order.
 *
 * Most cards print the number on one row: left to right, dropping anything
 * more than a digit's height off the row's median line (the expiry, the
 * valid-from date, a stray digit of the name).
 *
 * A "quick read" card prints its 16 digits as a 4 × 4 block. Exactly 16
 * digits spread well beyond one row, whose rows stack rather than sit side by
 * side, are read row by row.
 */
internal fun orderDigits(boxes: List<DigitBox>): List<DigitBox> {
  if (boxes.isEmpty()) return emptyList()

  val middle = median(boxes.map { it.centerY })
  val digitHeight = median(boxes.map { it.height })
  val spread = boxes.sumOf { abs(it.centerY - middle).toDouble() }.toFloat()

  if (spread > VERTICAL_SPREAD * digitHeight && boxes.size == QUICK_READ_DIGITS) {
    val rows = boxes.sortedBy { it.centerY }
      .chunked(QUICK_READ_ROW)
      .map { row -> row.sortedBy { it.left } }
    val first = rows[0]
    val second = rows[1]
    val stacked = second.first().centerX < first.last().centerX &&
      second.last().centerX > first.first().centerX
    if (stacked) return rows.flatten()
  }

  return boxes
    .sortedBy { it.left }
    .filter { abs(it.centerY - middle) <= digitHeight }
}

/** The card number in one frame's digit boxes, or null when they do not make one. */
internal fun readCardDigits(boxes: List<DigitBox>): String? {
  val number = orderDigits(suppressOverlaps(boxes)).joinToString("") { it.digit.toString() }
  if (number.length < PAN_MIN_DIGITS || number.length > PAN_MAX_DIGITS) return null
  return if (isLuhnValid(number)) number else null
}
