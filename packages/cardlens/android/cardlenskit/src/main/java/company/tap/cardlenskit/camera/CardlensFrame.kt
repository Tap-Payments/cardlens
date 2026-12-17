package company.tap.cardlenskit.camera

import company.tap.cardlenskit.scan.DigitBox

/** What the camera read in one frame. */
class CardlensFrame internal constructor(
  /** Every line read in the frame, top to bottom, left to right. Empty when it held no text. */
  val lines: List<String>,
  /**
   * The card digit model's candidate digits in the same frame, before any
   * overlap suppression. Empty unless CardlensCameraView.detectsDigits is on.
   */
  internal val digitCandidates: List<DigitBox> = emptyList(),
)
