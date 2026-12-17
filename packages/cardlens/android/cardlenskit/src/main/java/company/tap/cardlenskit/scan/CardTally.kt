// Frames → votes, and when enough frames agree.
//
// cardlens-core's scan.ts ("Many frames"), rule for rule, as CardlensKit's
// CardTally.swift is — scan.ts's comments say why each number is what it is.
// A single frame is not trusted: OCR misreads a digit, a glare hides one, a
// frame catches the card half in view. A value has to come back the same
// several times before it is used.

package company.tap.cardlenskit.scan

import java.util.Calendar
import java.util.Date

/**
 * Votes for each value read, in the order a JavaScript object lists its keys:
 * scan.ts keeps votes in one, and its "first seen wins a tie" is that order.
 * Keys that look like array indexes ("4242", not "0283" or a card number past
 * 2³² − 2) come first, smallest first; every other key follows in the order it
 * was first seen. Kept the same here, or a tie between two groups would settle
 * differently on Android than in a React Native app.
 */
internal data class Votes(
  val counts: Map<String, Int> = emptyMap(),
  private val firstSeen: List<String> = emptyList(),
) {
  val isEmpty: Boolean
    get() = counts.isEmpty()

  fun votingFor(value: String?): Votes {
    if (value == null) return this
    val seen = if (value in counts) firstSeen else firstSeen + value
    return Votes(counts + (value to (counts[value] ?: 0) + 1), seen)
  }

  /** The value with the most votes, if it has at least `needed`. First seen wins a tie. */
  /**
   * The leader, if it has at least [needed] AND more than half of all the
   * votes: two readings splitting the votes, or one among many scattered
   * misreads, is not agreement.
   */
  fun agreedLeader(needed: Int): String? {
    val best = leader(needed) ?: return null
    return if ((counts[best] ?: 0) * 2 > counts.values.sum()) best else null
  }

  fun leader(needed: Int): String? {
    var best: String? = null
    var bestCount = 0
    for (value in javaScriptKeyOrder(firstSeen)) {
      val count = counts[value] ?: 0
      if (count >= needed && (best == null || count > bestCount)) {
        best = value
        bestCount = count
      }
    }
    return best
  }

  private companion object {
    fun javaScriptKeyOrder(keys: List<String>): List<String> {
      val indexes = keys.mapNotNull { key -> arrayIndex(key)?.let { key to it } }
        .sortedBy { it.second }
        .map { it.first }
      val others = keys.filter { arrayIndex(it) == null }
      return indexes + others
    }

    /**
     * The number a key stands for when JavaScript treats it as an array index:
     * digits only, no leading zero (bar "0" itself), below 2³² − 1.
     */
    fun arrayIndex(key: String): Long? {
      if (key.isEmpty() || key.length > 10 || !key.all { it.isAsciiDigit() }) return null
      if (key != "0" && key.startsWith("0")) return null
      val value = key.toLong()
      return if (value < 4_294_967_295L) value else null
    }
  }
}

internal data class CardScanTally(
  val number: Votes = Votes(),
  val expiry: Votes = Votes(),
  val holderName: Votes = Votes(),
  val numberGroups: List<Votes> = List(NUMBER_GROUP_COUNT) { Votes() },
  val framesSinceNumber: Int? = null,
)

/** Times the same number must be read before it is believed. */
internal const val NUMBER_VOTES = 3
/**
 * Times the same expiry or name must be read — and those reads must also be
 * more than half of all that field's reads (agreedLeader). Nothing checks them
 * the way Luhn checks the number, and embossed letters and digits come back a
 * different way in nearly every frame.
 */
internal const val FIELD_VOTES = 3
/** The furthest ahead, in years, a card's expiry can be: issuers print at most about ten. */
internal const val EXPIRY_MAX_YEARS = 10
/**
 * Frames to keep looking for the expiry and the name once the number is in,
 * about two seconds at the scanner's rate.
 */
internal const val GRACE_FRAMES = 8
/** Times a group must be read at its position before it is used to assemble a number. */
internal const val GROUP_VOTES = 2

/**
 * The number the group votes make, once every position has a leader and the
 * joined digits pass Luhn and belong to a scheme; otherwise null.
 */
internal fun assembledNumber(groups: List<Votes>): String? {
  val leaders = groups.map { it.leader(GROUP_VOTES) }
  if (leaders.any { it == null }) return null
  val digits = leaders.joinToString("")
  return if (isLuhnValid(digits) && detectCardBrand(digits) != CardBrand.UNKNOWN) digits else null
}

/** One more frame's read, counted. */
/**
 * Whether an `MM/YY` expiry is one a card in use could carry on [today]: not
 * before this month (a card is valid through its expiry month), and at most
 * EXPIRY_MAX_YEARS ahead. A misread that lands outside is not voted for.
 */
internal fun isPlausibleExpiry(expiry: String, today: Date): Boolean {
  val match = Regex("^([0-9]{2})/([0-9]{2})$").matchEntire(expiry) ?: return false
  val month = match.groupValues[1].toInt()
  if (month !in 1..12) return false
  val expires = (2000 + match.groupValues[2].toInt()) * 12 + (month - 1)
  val calendar = Calendar.getInstance().apply { time = today }
  val now = calendar.get(Calendar.YEAR) * 12 + calendar.get(Calendar.MONTH)
  return expires >= now && expires <= now + EXPIRY_MAX_YEARS * 12
}

/** One more frame's read, counted. [today] decides which expiries are plausible; tests pass a fixed one. */
internal fun tallyCardScan(tally: CardScanTally, read: CardRead, today: Date = Date()): CardScanTally {
  val numberGroups = tally.numberGroups.mapIndexed { position, votes ->
    votes.votingFor(read.numberGroups?.get(position))
  }
  // A frame that read no whole number but shows the card votes for the number
  // its groups and the earlier frames' have assembled.
  val assembled = if (read.number == null && read.seesCard) assembledNumber(numberGroups) else null
  val number = tally.number.votingFor(read.number ?: assembled)
  val numberSettled = number.leader(NUMBER_VOTES) != null

  return CardScanTally(
    number = number,
    expiry = tally.expiry.votingFor(read.expiry?.takeIf { isPlausibleExpiry(it, today) }),
    holderName = tally.holderName.votingFor(read.holderName),
    numberGroups = numberGroups,
    framesSinceNumber = if (!numberSettled) null else (tally.framesSinceNumber?.plus(1) ?: 0),
  )
}

/**
 * The card, once the scan can stop; null while it should keep looking. Never
 * without the number.
 */
internal fun settledCardScan(tally: CardScanTally): ScannedCard? {
  val number = tally.number.leader(NUMBER_VOTES) ?: return null
  val framesSinceNumber = tally.framesSinceNumber ?: return null

  val expiry = tally.expiry.agreedLeader(FIELD_VOTES)
  val holderName = tally.holderName.agreedLeader(FIELD_VOTES)
  val complete = expiry != null && holderName != null
  if (!complete && framesSinceNumber < GRACE_FRAMES) return null

  return ScannedCard(formatCardNumber(cardDigits(number)), expiry, holderName)
}

/** How far the scan has got, for the screen to show. */
internal fun cardScanPhase(tally: CardScanTally, read: CardRead?): CardScanner.Phase {
  if (read == null || read.isEmpty) return CardScanner.Phase.SEARCHING
  if (!tally.number.isEmpty) return CardScanner.Phase.READING
  return if (read.seesCard) CardScanner.Phase.ANALYSING else CardScanner.Phase.SEARCHING
}
