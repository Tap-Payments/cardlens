import type { NativeSyntheticEvent, ViewProps } from 'react-native';

/**
 * One digit the card digit model is fairly sure of (confidence ≥ 0.5), before
 * any overlap suppression: the same digit usually comes back several times,
 * from neighbouring priors. Coordinates are 0–1 of the visible band.
 */
export type DetectedDigit = {
  digit: number;
  confidence: number;
  left: number;
  top: number;
  right: number;
  bottom: number;
};

/** What the camera read in one frame. */
export type FrameReadEvent = {
  /** Every line read in the frame, top to bottom, left to right. Empty when it held no text. */
  lines: string[];
  /** The card digit model's candidates in the same frame. Empty unless `detectsDigits`. */
  digits: DetectedDigit[];
};

export type CardlensViewProps = ViewProps & {
  /**
   * False keeps the preview live but stops reading frames — for the moment
   * between a result and leaving the screen. Defaults to true.
   */
  active?: boolean;
  /**
   * Turns the back camera's torch on, for a card in poor light or with
   * low-contrast embossing. Kept on across the camera stopping and starting
   * while another screen covers this one. Ignored on a camera with no torch.
   * Defaults to false.
   */
  torch?: boolean;
  /**
   * Also runs a model trained on payment cards (Stripe's SSD-OCR, MIT — see
   * models/README.md) over the visible band of every frame, and sends the
   * digits it found in `digits`. It reads raised (embossed) numbers the text
   * recognizer misreads. Defaults to true; turn it off only to compare or debug.
   */
  detectsDigits?: boolean;
  /** Fires for every frame the scanner reads, a few times a second, even when it read nothing. */
  onFrameRead?: (event: NativeSyntheticEvent<FrameReadEvent>) => void;
};
