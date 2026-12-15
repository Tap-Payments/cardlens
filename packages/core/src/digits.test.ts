import { describe, expect, it } from 'vitest';

import {
  type DigitBox,
  DIGIT_LIMIT,
  orderDigits,
  readCardDigits,
  suppressOverlaps,
} from './digits';

const VISA = '4242424242424242';
const AMEX = '378282246310005';

const DIGIT_WIDTH = 0.04;
const DIGIT_HEIGHT = 0.06;

/** A digit box at a position, one row of a card. */
function box(digit: number, left: number, top = 0.5, confidence = 0.9): DigitBox {
  return {
    digit,
    confidence,
    left,
    top,
    right: left + DIGIT_WIDTH,
    bottom: top + DIGIT_HEIGHT,
  };
}

/** A number printed on one row, left to right. */
function row(number: string, top = 0.5): DigitBox[] {
  return [...number].map((digit, i) => box(Number(digit), 0.05 + i * 0.05, top));
}

/** The same number as a 4 × 4 quick-read block. */
function quickRead(number: string): DigitBox[] {
  return [...number].map((digit, i) =>
    box(Number(digit), 0.3 + (i % 4) * 0.05, 0.1 + Math.floor(i / 4) * 0.15),
  );
}

/** Boxes in an order that is not reading order. */
const shuffled = (boxes: DigitBox[]) => [...boxes].reverse();

describe('suppressOverlaps', () => {
  it('keeps one box where the model found the same digit twice, almost on top of itself', () => {
    const kept = suppressOverlaps([box(4, 0.1, 0.5, 0.8), box(4, 0.101, 0.5, 0.95)]);
    expect(kept).toEqual([box(4, 0.101, 0.5, 0.95)]);
  });

  it('keeps two boxes of the same digit that sit apart', () => {
    expect(suppressOverlaps([box(4, 0.1), box(4, 0.3)])).toHaveLength(2);
  });

  it('keeps overlapping boxes of different digits', () => {
    expect(suppressOverlaps([box(1, 0.1), box(7, 0.1)])).toHaveLength(2);
  });

  it('keeps at most DIGIT_LIMIT boxes of one digit', () => {
    const many = Array.from({ length: DIGIT_LIMIT + 5 }, (_, i) => box(1, i * 0.05));
    expect(suppressOverlaps(many)).toHaveLength(DIGIT_LIMIT);
  });
});

describe('orderDigits', () => {
  it('reads one row left to right', () => {
    const ordered = orderDigits(shuffled(row(VISA)));
    expect(ordered.map((b) => b.digit).join('')).toBe(VISA);
  });

  it('drops a digit well off the number row, like the expiry', () => {
    const boxes = [...row(VISA), box(1, 0.3, 0.8)];
    expect(
      orderDigits(boxes)
        .map((b) => b.digit)
        .join(''),
    ).toBe(VISA);
  });

  it('reads a 4 × 4 quick-read block row by row', () => {
    const ordered = orderDigits(shuffled(quickRead(VISA)));
    expect(ordered.map((b) => b.digit).join('')).toBe(VISA);
  });

  it('reads nothing from no boxes', () => {
    expect(orderDigits([])).toEqual([]);
  });
});

describe('readCardDigits', () => {
  it('reads a 16-digit number on one row', () => {
    expect(readCardDigits(row(VISA))).toBe(VISA);
  });

  it('reads a 15-digit Amex number', () => {
    expect(readCardDigits(row(AMEX))).toBe(AMEX);
  });

  it('reads a quick-read card', () => {
    expect(readCardDigits(quickRead(VISA))).toBe(VISA);
  });

  it('reads the number once when each digit came back from several boxes', () => {
    const doubled = row(VISA).flatMap((b) => [b, { ...b, left: b.left + 0.001, confidence: 0.6 }]);
    expect(readCardDigits(doubled)).toBe(VISA);
  });

  it('turns down digits that fail Luhn', () => {
    expect(readCardDigits(row('4242424242424241'))).toBeUndefined();
  });

  it('turns down a run too short to be a card number', () => {
    expect(readCardDigits(row('424242424242'))).toBeUndefined();
  });

  it('reads nothing from no boxes', () => {
    expect(readCardDigits([])).toBeUndefined();
  });
});
