// cardlens-core's digits.test.ts, case for case, against the Kotlin port.

package company.tap.cardlenskit.scan

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

private const val VISA = "4242424242424242"
private const val AMEX = "378282246310005"

private const val DIGIT_WIDTH = 0.04f
private const val DIGIT_HEIGHT = 0.06f

/** A digit box at a position, one row of a card. */
private fun box(digit: Int, left: Float, top: Float = 0.5f, confidence: Float = 0.9f) =
  DigitBox(digit, confidence, left, top, left + DIGIT_WIDTH, top + DIGIT_HEIGHT)

/** A number printed on one row, left to right. */
private fun row(number: String, top: Float = 0.5f) =
  number.mapIndexed { i, digit -> box(digit.digitToInt(), 0.05f + i * 0.05f, top) }

/** The same number as a 4 × 4 quick-read block. */
private fun quickRead(number: String) =
  number.mapIndexed { i, digit -> box(digit.digitToInt(), 0.3f + (i % 4) * 0.05f, 0.1f + (i / 4) * 0.15f) }

private fun List<DigitBox>.digits() = joinToString("") { it.digit.toString() }

class CardDigitsTest {
  // suppressOverlaps

  @Test fun `keeps one box where the model found the same digit twice, almost on top of itself`() {
    val kept = suppressOverlaps(listOf(box(4, 0.1f, 0.5f, 0.8f), box(4, 0.101f, 0.5f, 0.95f)))
    assertEquals(listOf(box(4, 0.101f, 0.5f, 0.95f)), kept)
  }

  @Test fun `keeps two boxes of the same digit that sit apart`() {
    assertEquals(2, suppressOverlaps(listOf(box(4, 0.1f), box(4, 0.3f))).size)
  }

  @Test fun `keeps overlapping boxes of different digits`() {
    assertEquals(2, suppressOverlaps(listOf(box(1, 0.1f), box(7, 0.1f))).size)
  }

  @Test fun `keeps at most DIGIT_LIMIT boxes of one digit`() {
    val many = List(DIGIT_LIMIT + 5) { box(1, it * 0.05f) }
    assertEquals(DIGIT_LIMIT, suppressOverlaps(many).size)
  }

  // orderDigits

  @Test fun `reads one row left to right`() {
    assertEquals(VISA, orderDigits(row(VISA).reversed()).digits())
  }

  @Test fun `drops a digit well off the number row, like the expiry`() {
    assertEquals(VISA, orderDigits(row(VISA) + box(1, 0.3f, 0.8f)).digits())
  }

  @Test fun `reads a 4 x 4 quick-read block row by row`() {
    assertEquals(VISA, orderDigits(quickRead(VISA).reversed()).digits())
  }

  @Test fun `orders nothing from no boxes`() {
    assertEquals(emptyList<DigitBox>(), orderDigits(emptyList()))
  }

  // readCardDigits

  @Test fun `reads a 16-digit number on one row`() {
    assertEquals(VISA, readCardDigits(row(VISA)))
  }

  @Test fun `reads a 15-digit Amex number`() {
    assertEquals(AMEX, readCardDigits(row(AMEX)))
  }

  @Test fun `reads a quick-read card`() {
    assertEquals(VISA, readCardDigits(quickRead(VISA)))
  }

  @Test fun `reads the number once when each digit came back from several boxes`() {
    val doubled = row(VISA).flatMap { listOf(it, it.copy(left = it.left + 0.001f, confidence = 0.6f)) }
    assertEquals(VISA, readCardDigits(doubled))
  }

  @Test fun `turns down digits that fail Luhn`() {
    assertNull(readCardDigits(row("4242424242424241")))
  }

  @Test fun `turns down a run too short to be a card number`() {
    assertNull(readCardDigits(row("424242424242")))
  }

  @Test fun `reads nothing from no boxes`() {
    assertNull(readCardDigits(emptyList()))
  }
}
