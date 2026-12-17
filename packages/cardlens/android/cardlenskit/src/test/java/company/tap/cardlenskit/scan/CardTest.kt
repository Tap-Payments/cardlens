// Card.kt against packages/core/fixtures/card.json.

package company.tap.cardlenskit.scan

import java.util.Locale
import org.junit.Test

class CardTest {
  private val fixtures = Fixtures.load("card")

  @Test
  fun `formats card numbers as the fixtures say`() {
    val mismatches = Mismatches()
    for (item in fixtures.cases("formatCardNumber")) {
      mismatches.check(formatCardNumber(item.getString("input")), item.string("expected"), item.getString("name"))
    }
    mismatches.assertNone()
  }

  @Test
  fun `detects card brands as the fixtures say`() {
    val mismatches = Mismatches()
    for (item in fixtures.cases("detectCardBrand")) {
      val brand = detectCardBrand(item.getString("input")).name.lowercase(Locale.ROOT)
      mismatches.check(brand, item.string("expected"), item.getString("name"))
    }
    mismatches.assertNone()
  }

  @Test
  fun `checks Luhn as the fixtures say`() {
    val mismatches = Mismatches()
    for (item in fixtures.cases("isLuhnValid")) {
      mismatches.check(isLuhnValid(item.getString("input")), item.getBoolean("expected"), item.getString("name"))
    }
    mismatches.assertNone()
  }
}
