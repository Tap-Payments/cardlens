// The cases live in fixtures/scan.json, where CardlensKit's Swift tests read
// them too, so scan.ts and its Swift port are held to the same answers. Only
// what is particular to JavaScript stays written out here.

import { readFileSync } from 'node:fs';

import { describe, expect, it } from 'vitest';

import {
  assembledNumber,
  type CardRead,
  type CardScanPhase,
  type CardScanTally,
  cardScanPhase,
  EMPTY_CARD_SCAN_TALLY,
  EXPIRY_MAX_YEARS,
  FIELD_VOTES,
  GRACE_FRAMES,
  GROUP_VOTES,
  NUMBER_VOTES,
  readCardText,
  type ScannedCard,
  settledCardScan,
  tallyCardScan,
  withDetectedNumber,
} from './scan';

/** A read as the fixtures write it: null marks a field that must be absent. */
type ExpectedRead = { [Key in keyof CardRead]: CardRead[Key] | null };

type Frame = { read: CardRead; times?: number } | { lines: string[]; times?: number };

type ScanFixtures = {
  today: string;
  constants: {
    numberVotes: number;
    fieldVotes: number;
    graceFrames: number;
    groupVotes: number;
    expiryMaxYears: number;
  };
  readCardText: { name: string; lines: string[]; exact?: boolean; expected: ExpectedRead }[];
  withDetectedNumber: {
    name: string;
    read: CardRead;
    detected: string | null;
    exact?: boolean;
    expected: ExpectedRead;
  }[];
  assembledNumber: { name: string; groups: [string, number][][]; expected: string | null }[];
  tally: {
    name: string;
    frames: Frame[];
    settled?: ScannedCard | null;
    phase?: CardScanPhase;
    numberVotes?: Record<string, number>;
  }[];
};

const fixtures = JSON.parse(
  readFileSync(new URL('../fixtures/scan.json', import.meta.url), 'utf8'),
) as ScanFixtures;

/** Checks a read against the fixture's expectation, as the fixture file describes. */
function expectRead(read: CardRead, expected: ExpectedRead, exact = false) {
  if (exact) {
    expect(read).toEqual(expected);
    return;
  }
  for (const [key, value] of Object.entries(expected)) {
    if (value === null) expect(read).not.toHaveProperty(key);
    else expect(read[key as keyof CardRead]).toEqual(value);
  }
}

describe('constants', () => {
  it('are the values the fixtures were written for', () => {
    expect({
      numberVotes: NUMBER_VOTES,
      fieldVotes: FIELD_VOTES,
      graceFrames: GRACE_FRAMES,
      groupVotes: GROUP_VOTES,
      expiryMaxYears: EXPIRY_MAX_YEARS,
    }).toEqual(fixtures.constants);
  });
});

describe('readCardText', () => {
  it.each(fixtures.readCardText)('$name', ({ lines, exact, expected }) => {
    expectRead(readCardText(lines), expected, exact);
  });
});

describe('withDetectedNumber', () => {
  it.each(fixtures.withDetectedNumber)('$name', ({ read, detected, exact, expected }) => {
    expectRead(withDetectedNumber(read, detected ?? undefined), expected, exact);
  });

  it('hands back the same read when the model found no number', () => {
    const read: CardRead = { expiry: '12/28' };
    expect(withDetectedNumber(read, undefined)).toBe(read);
  });
});

describe('assembledNumber', () => {
  it.each(fixtures.assembledNumber)('$name', ({ groups, expected }) => {
    // Built vote by vote, as tallyCardScan builds them, so the object's keys
    // fall in the order a real tally's would.
    const votes = groups.map((position) => {
      const counts: Record<string, number> = {};
      for (const [group, times] of position) counts[group] = (counts[group] ?? 0) + times;
      return counts;
    });
    expect(assembledNumber(votes)).toBe(expected ?? undefined);
  });
});

describe('tallyCardScan / settledCardScan / cardScanPhase', () => {
  // Local midday, so the date is the fixture's whatever the time zone.
  const today = new Date(`${fixtures.today}T12:00:00`);

  it.each(fixtures.tally)('$name', ({ frames, settled, phase, numberVotes }) => {
    let tally: CardScanTally = EMPTY_CARD_SCAN_TALLY;
    let last: CardRead | null = null;
    for (const frame of frames) {
      const read = 'lines' in frame ? readCardText(frame.lines) : frame.read;
      for (let i = 0; i < (frame.times ?? 1); i += 1) tally = tallyCardScan(tally, read, today);
      last = read;
    }

    if (settled !== undefined) expect(settledCardScan(tally)).toEqual(settled);
    if (phase !== undefined) expect(cardScanPhase(tally, last)).toBe(phase);
    if (numberVotes !== undefined) expect(tally.number).toEqual(numberVotes);
  });

  it('does not mutate the tally it is given', () => {
    const before = JSON.stringify(EMPTY_CARD_SCAN_TALLY);
    tallyCardScan(EMPTY_CARD_SCAN_TALLY, {
      number: '4242424242424242',
      expiry: '08/29',
      holderName: 'NOOR AL SAYED',
    });
    expect(JSON.stringify(EMPTY_CARD_SCAN_TALLY)).toBe(before);
  });
});
