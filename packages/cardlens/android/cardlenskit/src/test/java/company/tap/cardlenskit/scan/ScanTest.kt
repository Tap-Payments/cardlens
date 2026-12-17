// CardText.kt and CardTally.kt against packages/core/fixtures/scan.json.

package company.tap.cardlenskit.scan

import java.util.Calendar
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Test

class ScanTest {
  private val fixtures = Fixtures.load("scan")

  @Test
  fun `uses the fixtures' vote counts`() {
    val constants = fixtures.getJSONObject("constants")
    assertEquals(constants.getInt("numberVotes"), NUMBER_VOTES)
    assertEquals(constants.getInt("fieldVotes"), FIELD_VOTES)
    assertEquals(constants.getInt("graceFrames"), GRACE_FRAMES)
    assertEquals(constants.getInt("groupVotes"), GROUP_VOTES)
    assertEquals(constants.getInt("expiryMaxYears"), EXPIRY_MAX_YEARS)
  }

  @Test
  fun `reads one frame's lines as the fixtures say`() {
    val mismatches = Mismatches()
    for (item in fixtures.cases("readCardText")) {
      val lines = item.getJSONArray("lines").strings().map { it!! }
      mismatches.checkRead(
        readCardText(lines),
        item.getJSONObject("expected"),
        item.optBoolean("exact", false),
        item.getString("name"),
      )
    }
    mismatches.assertNone()
  }

  @Test
  fun `adds the digit model's number as the fixtures say`() {
    val mismatches = Mismatches()
    for (item in fixtures.cases("withDetectedNumber")) {
      val read = withDetectedNumber(cardRead(item.getJSONObject("read")), item.string("detected"))
      mismatches.checkRead(read, item.getJSONObject("expected"), item.optBoolean("exact", false), item.getString("name"))
    }
    mismatches.assertNone()
  }

  @Test
  fun `assembles numbers from group votes as the fixtures say`() {
    val mismatches = Mismatches()
    for (item in fixtures.cases("assembledNumber")) {
      // Built vote by vote, in the order the fixture lists the groups, as
      // tallyCardScan builds them.
      val positions = item.getJSONArray("groups")
      val groups = (0 until positions.length()).map { index ->
        val entries = positions.getJSONArray(index)
        (0 until entries.length()).fold(Votes()) { votes, entryIndex ->
          val entry = entries.getJSONArray(entryIndex)
          (0 until entry.getInt(1)).fold(votes) { next, _ -> next.votingFor(entry.getString(0)) }
        }
      }
      mismatches.check(assembledNumber(groups), item.string("expected"), item.getString("name"))
    }
    mismatches.assertNone()
  }

  @Test
  fun `counts frames as the fixtures say`() {
    // Local midday on the fixture's date, so it is that date whatever the time zone.
    val (year, month, day) = fixtures.getString("today").split("-").map { it.toInt() }
    val today = Calendar.getInstance().apply { clear(); set(year, month - 1, day, 12, 0) }.time
    val mismatches = Mismatches()
    for (item in fixtures.cases("tally")) {
      val name = item.getString("name")
      var tally = CardScanTally()
      var last: CardRead? = null
      val frames = item.getJSONArray("frames")
      for (index in 0 until frames.length()) {
        val frame = frames.getJSONObject(index)
        val read = frame.optJSONArray("lines")?.let { lines -> readCardText(lines.strings().map { it!! }) }
          ?: cardRead(frame.getJSONObject("read"))
        repeat(frame.optInt("times", 1)) { tally = tallyCardScan(tally, read, today) }
        last = read
      }

      if (item.has("settled")) {
        val expected = item.optJSONObject("settled")?.let {
          ScannedCard(it.getString("number"), it.string("expiry"), it.string("holderName"))
        }
        mismatches.check(settledCardScan(tally), expected, "$name: settled")
      }
      if (item.has("phase")) {
        val phase = cardScanPhase(tally, last).name.lowercase(Locale.ROOT)
        mismatches.check(phase, item.getString("phase"), "$name: phase")
      }
      item.optJSONObject("numberVotes")?.let { votes ->
        val expected = votes.keySet().associateWith { votes.getInt(it) }
        mismatches.check(tally.number.counts, expected, "$name: numberVotes")
      }
    }
    mismatches.assertNone()
  }

  /** A fixture key this suite does not check would pass unnoticed: fail on one instead. */
  @Test
  fun `checks every kind of case in the fixtures`() {
    val checked = setOf("\$comment", "today", "constants", "readCardText", "withDetectedNumber", "assembledNumber", "tally")
    assertEquals(emptySet<String>(), fixtures.keySet() - checked)
    assertEquals(emptySet<String>(), Fixtures.load("card").keySet() - setOf("\$comment", "formatCardNumber", "detectCardBrand", "isLuhnValid"))
  }
}
