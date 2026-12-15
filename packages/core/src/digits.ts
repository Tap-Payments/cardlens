// The card number, from the digit boxes a card-trained model found in one
// frame.
//
// The scanner (`@tap-payments/cardlens`, with `detectsDigits`) runs Stripe's
// SSD-OCR model (MIT) and hands over every digit it is at least 50% sure of —
// raw, so the same printed digit usually comes back several times from
// neighbouring boxes. Three steps make a number of them, ported from Stripe's
// SSDOcr.kt / SSD.kt (stripe-android v21.29.2):
//
//   suppressOverlaps   one box per printed digit
//   orderDigits        reading order: one row, or the 4 × 4 "quick read" block
//   readCardDigits     the digits joined, kept only if they are a card number
//
// Like the text reader, a single frame is not trusted: the result is one vote
// in cardScan's tally.

import { isLuhnValid, PAN_MAX_DIGITS, PAN_MIN_DIGITS } from './card';

/** One candidate digit. Coordinates are 0–1 of the card image, top-left origin. */
export type DigitBox = {
  digit: number;
  confidence: number;
  left: number;
  top: number;
  right: number;
  bottom: number;
};

/** Boxes of the same digit overlapping this much are one digit. */
export const DIGIT_OVERLAP = 0.5;
/** The most boxes of one digit a card can hold: Stripe's limit. */
export const DIGIT_LIMIT = 20;
/** Only the strongest this many boxes of a digit are looked at. */
const DIGIT_CANDIDATES = 200;
/** A row this much further from the median than a digit is tall is not the number's row. */
export const VERTICAL_SPREAD = 2;
/** A quick-read card prints 16 digits as four rows of four. */
export const QUICK_READ_DIGITS = 16;
const QUICK_READ_ROW = 4;

const width = (box: DigitBox) => Math.max(0, Math.min(box.right - box.left, 1000));
const height = (box: DigitBox) => Math.max(0, Math.min(box.bottom - box.top, 1000));
const centerX = (box: DigitBox) => (box.left + box.right) / 2;
const centerY = (box: DigitBox) => (box.top + box.bottom) / 2;

function overlap(a: DigitBox, b: DigitBox): number {
  const shared = {
    ...a,
    left: Math.max(a.left, b.left),
    top: Math.max(a.top, b.top),
    right: Math.min(a.right, b.right),
    bottom: Math.min(a.bottom, b.bottom),
  };
  const sharedArea = width(shared) * height(shared);
  return sharedArea / (width(a) * height(a) + width(b) * height(b) - sharedArea + 1e-5);
}

/**
 * One box per printed digit: for each digit, the strongest box wins and every
 * box of the same digit overlapping it by DIGIT_OVERLAP or more is dropped.
 * Boxes of DIFFERENT digits never suppress each other — that is the model
 * hesitating between two digits, and the stronger read is left to layout and
 * Luhn.
 */
export function suppressOverlaps(boxes: DigitBox[]): DigitBox[] {
  const kept: DigitBox[] = [];
  for (let digit = 0; digit <= 9; digit += 1) {
    const remaining = boxes
      .filter((box) => box.digit === digit)
      .sort((a, b) => b.confidence - a.confidence)
      .slice(0, DIGIT_CANDIDATES);
    let picked = 0;
    while (remaining.length > 0 && picked < DIGIT_LIMIT) {
      const best = remaining.shift() as DigitBox;
      kept.push(best);
      picked += 1;
      for (let i = remaining.length - 1; i >= 0; i -= 1) {
        if (overlap(best, remaining[i] as DigitBox) >= DIGIT_OVERLAP) remaining.splice(i, 1);
      }
    }
  }
  return kept;
}

const median = (values: number[]) =>
  [...values].sort((a, b) => a - b)[Math.floor(values.length / 2)] as number;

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
export function orderDigits(boxes: DigitBox[]): DigitBox[] {
  if (boxes.length === 0) return [];

  const middle = median(boxes.map(centerY));
  const digitHeight = median(boxes.map(height));
  const spread = boxes.reduce((sum, box) => sum + Math.abs(centerY(box) - middle), 0);

  if (spread > VERTICAL_SPREAD * digitHeight && boxes.length === QUICK_READ_DIGITS) {
    const byRow = [...boxes].sort((a, b) => centerY(a) - centerY(b));
    const rows: DigitBox[][] = [];
    for (let i = 0; i < byRow.length; i += QUICK_READ_ROW) {
      rows.push(byRow.slice(i, i + QUICK_READ_ROW).sort((a, b) => a.left - b.left));
    }
    const [first, second] = rows as [DigitBox[], DigitBox[]];
    const stacked =
      centerX(second[0] as DigitBox) < centerX(first[first.length - 1] as DigitBox) &&
      centerX(second[second.length - 1] as DigitBox) > centerX(first[0] as DigitBox);
    if (stacked) return rows.flat();
  }

  return [...boxes]
    .sort((a, b) => a.left - b.left)
    .filter((box) => Math.abs(centerY(box) - middle) <= digitHeight);
}

/** The card number in one frame's digit boxes, or undefined when they do not make one. */
export function readCardDigits(boxes: DigitBox[]): string | undefined {
  const number = orderDigits(suppressOverlaps(boxes))
    .map((box) => box.digit)
    .join('');
  if (number.length < PAN_MIN_DIGITS || number.length > PAN_MAX_DIGITS) return undefined;
  return isLuhnValid(number) ? number : undefined;
}
