// Turns the frames a CardlensCameraView reads into one card.
//
// Every frame is read (CardText) and counted (CardTally). Once enough frames
// agree, the scan stops reading and hands the card back. What happens next —
// a vibration, showing the card over the camera, filling a form — is the
// app's. Call `reset()` to scan again.
//
// The Kotlin counterpart of @tap-payments/cardlens's useCardScanner and of
// CardlensKit's CardScanner.swift: it only holds the running tally and calls
// the rules, which are all in CardText and CardTally.
//
//   val scanner = CardScanner()
//   camera.onFrameRead = { frame ->
//     scanner.read(frame)?.let { card -> /* use card */ }
//   }
//
// Not thread-safe: use it from one thread. The camera's onFrameRead is called
// on the main thread.

package company.tap.cardlenskit.scan

import company.tap.cardlenskit.camera.CardlensFrame

/** The card a scan settled on. The number is always there; the others when they were read. */
data class ScannedCard(
  /** Grouped in fours: `4242 4242 4242 4242`. */
  val number: String,
  /** `MM/YY`. */
  val expiry: String? = null,
  /** As printed. */
  val holderName: String? = null,
)

class CardScanner {
  /** How far the scan has got. */
  enum class Phase {
    /** Nothing that looks like a card in view. */
    SEARCHING,
    /** Card text in view, no number read yet. */
    ANALYSING,
    /** A number is being read, waiting for frames to agree. */
    READING,
  }

  /** The settled card, once there is one. Frames are ignored from then on. */
  var card: ScannedCard? = null
    private set

  var phase: Phase = Phase.SEARCHING
    private set

  private var tally = CardScanTally()

  /**
   * Counts one frame. Returns the card on the frame that settled it, and null
   * before and after.
   */
  fun read(frame: CardlensFrame): ScannedCard? = read(frame.lines, readCardDigits(frame.digitCandidates))

  /**
   * Counts one frame's lines, with the number a card digit model found in the
   * same frame when there is one.
   */
  internal fun read(lines: List<String>, detectedNumber: String? = null): ScannedCard? {
    if (card != null) return null

    val frameRead = withDetectedNumber(readCardText(lines), detectedNumber)
    tally = tallyCardScan(tally, frameRead)
    val settled = settledCardScan(tally)
    phase = if (settled == null) cardScanPhase(tally, frameRead) else Phase.READING
    card = settled
    return settled
  }

  /** Forgets everything read, to scan again. */
  fun reset() {
    tally = CardScanTally()
    phase = Phase.SEARCHING
    card = null
  }

  companion object {
    /**
     * How long the read card is meant to stay on screen before it is used, in
     * milliseconds: the number, expiry and name drawn over the camera, long
     * enough for the user to see what was read.
     */
    const val CAPTURED_HOLD_MS = 1_000L
  }
}
