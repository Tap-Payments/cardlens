package company.tap.cardlenskit.scan

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * The scanner end to end, over the lines a camera would hand it. The rules
 * themselves are held to the shared fixtures (packages/core/fixtures).
 */
class CardScannerTest {
  private val card = listOf("VISA", "4263 5582 0283 8315", "VALID THRU 08/29", "JANE A DOE")

  @Test
  fun `settles on the card once enough frames agree`() {
    val scanner = CardScanner()
    val results = (1..3).map { scanner.read(card) }

    assertEquals(listOf(null, null), results.take(2))
    assertEquals(ScannedCard("4263 5582 0283 8315", "08/29", "JANE A DOE"), results.last())
    assertEquals(CardScanner.Phase.READING, scanner.phase)
  }

  @Test
  fun `ignores frames once settled, until reset`() {
    val scanner = CardScanner()
    repeat(3) { scanner.read(card) }

    assertNull(scanner.read(card))
    scanner.reset()
    assertNull(scanner.card)
    assertEquals(CardScanner.Phase.SEARCHING, scanner.phase)
  }

  @Test
  fun `turns lookalike letters back into digits`() {
    assertEquals("4263558202838315", readCardText(listOf("4263 SS82 O283 8315")).number)
  }

  @Test
  fun `prints the expiry in ASCII digits whatever the phone's language`() {
    val locale = java.util.Locale.getDefault()
    java.util.Locale.setDefault(java.util.Locale.forLanguageTag("ar-SA-u-nu-arab"))
    try {
      assertEquals("08/29", readCardText(listOf("08/29")).expiry)
    } finally {
      java.util.Locale.setDefault(locale)
    }
  }

  @Test
  fun `treats Unicode spaces as JavaScript does`() {
    // A no-break space, which Java's own \s would not take for a space.
    assertEquals("JANE DOE", readCardText(listOf("JANE\u00A0DOE")).holderName)
  }
}
