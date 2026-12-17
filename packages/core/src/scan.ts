// What a camera frame says about a card, and when enough frames agree.
//
// The scanner (`@tap-payments/cardlens`) hands over the lines of text it read, a
// few times a second, with no idea what they are. Two pure steps make a card
// of them:
//
//   readCardText    one frame → the number, expiry and name it shows, if any
//   tallyCardScan   frames → votes; `settledCardScan` says when to stop
//
// A single frame is not trusted. OCR misreads a digit, a glare hides one, a
// frame catches the card half in view — so a value has to come back the same
// several times before it is used. Luhn throws out nearly every misread
// number on its own; agreement throws out the rest. The expiry and the name
// have no checksum, so they need more: most of their reads must agree, and an
// expiry must be a date a card in use could carry. When they do not, they are
// left out — an empty field the user fills beats a wrong one they miss.

import {
  cardDigits,
  detectCardBrand,
  formatCardNumber,
  isLuhnValid,
  PAN_MAX_DIGITS,
  PAN_MIN_DIGITS,
} from './card';

/** The card a scan settled on. The number is always there; the others when they were read. */
export type ScannedCard = {
  /** Grouped in fours: `4242 4242 4242 4242`. */
  number: string;
  /** `MM/YY`. */
  expiry?: string;
  /** As printed. */
  holderName?: string;
};

/** What one frame showed. Each field is absent when the frame did not show it. */
export type CardRead = {
  /** Digits only, Luhn-valid. */
  number?: string;
  /** `MM/YY`. */
  expiry?: string;
  /** As printed — embossed names are upper case. */
  holderName?: string;
  /**
   * The frame shows text a card carries — a number read, an expiry, or a run
   * of digits too long to be anything else — whether or not a number could be
   * made of it. What tells "a card is in front of the camera but its number
   * has not come through" from "nothing is there".
   */
  seesCard?: true;
  /**
   * The four groups of a 4-4-4-4 number, by position, as far as this frame
   * could place them — null where it could not. Present only when the frame
   * placed at least one. See readNumberGroups.
   */
  numberGroups?: (string | null)[];
};

// ---- One frame

/**
 * Letters OCR reads where a card has a digit. Applied only inside a token that
 * already has a digit in it, so "VISA" stays "VISA" while "4O12" becomes 4012.
 * ML Kit misreads embossed digits more than Vision does, and A, T, U, g and q
 * are its usual ones.
 */
const DIGIT_LOOKALIKES: Record<string, string> = {
  O: '0',
  o: '0',
  Q: '0',
  D: '0',
  U: '0',
  I: '1',
  l: '1',
  i: '1',
  '|': '1',
  Z: '2',
  z: '2',
  // An embossed 2's flat top and tight loop, as ML Kit sees it on a Redmi 8.
  P: '2',
  A: '4',
  S: '5',
  s: '5',
  b: '6',
  G: '6',
  T: '7',
  B: '8',
  g: '9',
  q: '9',
};

const LOOKALIKE_CHARS = /[OoQDUIli|ZzPASsbGTBgq]/g;
const LOOKALIKE_TOKEN = /^[\d/.\-OoQDUIli|ZzPASsbGTBgq]+$/;

/** One line with lookalike letters turned back into digits where they sit among digits. */
function normaliseDigits(line: string): string {
  return line
    .split(/(\s+)/)
    .map((token) =>
      /\d/.test(token) && LOOKALIKE_TOKEN.test(token)
        ? token.replace(LOOKALIKE_CHARS, (char) => DIGIT_LOOKALIKES[char] ?? char)
        : token,
    )
    .join('');
}

/**
 * A line that is nothing but digits and the gaps between their groups. ML Kit
 * returns an embossed number's gaps as one space, several, a dash or a dot,
 * where Vision returns one space.
 */
const DIGIT_GROUPS = /^[\d .-]+$/;

/** A run of digit groups, and the gap between two groups. */
const DIGIT_RUN = /\d(?:[ .-]*\d)*/g;
const GROUP_GAP = /[ .-]+/;

function numberCandidates(lines: string[]): string[] {
  const candidates: string[] = [];

  // Within a line: every run of digit groups joined by spaces, dashes or
  // dots, and every contiguous slice of its groups — so a number that shares
  // its line with something else ("4242 4242 4242 4242 12", a vertical
  // card's expiry) is still found inside the longer run.
  for (const line of lines) {
    for (const run of line.match(DIGIT_RUN) ?? []) {
      const groups = run.split(GROUP_GAP);
      for (let start = 0; start < groups.length; start += 1) {
        let digits = '';
        for (let end = start; end < groups.length; end += 1) {
          digits += groups[end];
          if (digits.length > PAN_MAX_DIGITS) break;
          candidates.push(digits);
        }
      }
    }
  }

  // Across lines: a number printed in groups can come back as one line per
  // group (the scanner orders a row left to right), so join consecutive
  // all-digit lines and try every length the join passes through.
  for (let start = 0; start < lines.length; start += 1) {
    let digits = '';
    for (let end = start; end < lines.length && DIGIT_GROUPS.test(lines[end]); end += 1) {
      digits += lines[end].replace(/\D/g, '');
      if (digits.length > PAN_MAX_DIGITS) break;
      if (end > start) candidates.push(digits);
    }
  }

  return candidates.filter(
    (digits) =>
      digits.length >= PAN_MIN_DIGITS && digits.length <= PAN_MAX_DIGITS && isLuhnValid(digits),
  );
}

/**
 * The card number. A candidate whose prefix belongs to a scheme beats one that
 * belongs to none: a random 16-digit run passes Luhn one time in ten, and an
 * account number printed on the back is exactly that.
 */
function readNumber(lines: string[]): string | undefined {
  const candidates = numberCandidates(lines);
  return candidates.find((digits) => detectCardBrand(digits) !== 'unknown') ?? candidates[0];
}

/**
 * MM/YY or MM/20YY, with a slash or a dash, not glued to other digits. The
 * four-digit year must start 20, or a dashed card number's "1012-3456" would
 * read as October '56.
 */
const EXPIRY = /(?:^|\D)(0[1-9]|1[0-2]) ?[/-] ?(20\d{2}|\d{2})(?!\d)/g;

/**
 * The expiry. When a card prints two dates — VALID FROM and VALID THRU — the
 * later one is the expiry, whichever side of the card it sits on.
 */
function readExpiry(lines: string[]): string | undefined {
  let latest: { month: number; year: number } | undefined;

  for (const line of lines) {
    for (const match of line.matchAll(EXPIRY)) {
      const month = Number(match[1]);
      const year = Number(match[2].slice(-2));
      if (latest == null || year * 12 + month > latest.year * 12 + latest.month) {
        latest = { month, year };
      }
    }
  }

  return latest == null
    ? undefined
    : `${String(latest.month).padStart(2, '0')}/${String(latest.year).padStart(2, '0')}`;
}

/**
 * Words printed on cards that are never a cardholder's name: labels, schemes,
 * tiers, and the lines on the back. Upper case, compared per word.
 */
const NOT_A_NAME = new Set([
  'AMERICAN',
  'AMEX',
  'AUTHORIZED',
  'BANK',
  'BLACK',
  'BUSINESS',
  'CARD',
  'CARDHOLDER',
  'CASHBACK',
  'CLASSIC',
  'CONTACTLESS',
  'CORPORATE',
  'CREDIT',
  'CUSTOMER',
  'DATE',
  'DEBIT',
  'ELECTRONIC',
  'ELITE',
  'EXP',
  'EXPIRES',
  'EXPIRY',
  'EXPRESS',
  'FROM',
  'GOLD',
  'GOOD',
  'INFINITE',
  'INTERNATIONAL',
  'MADA',
  'MAESTRO',
  'MASTERCARD',
  'MEMBER',
  'MONTH',
  'ONLY',
  'PLATINUM',
  'PREMIER',
  'PREMIUM',
  'PREPAID',
  'REWARDS',
  'SERVICE',
  'SIGNATURE',
  'SINCE',
  'SILVER',
  'THRU',
  'THROUGH',
  'TITANIUM',
  'UNTIL',
  'USE',
  'VALID',
  'VISA',
  'WORLD',
  'YEAR',
]);

/** ISO/IEC 7813 caps the name on the track at 26 characters; embossing follows it. */
const NAME_MAX_LENGTH = 26;
const NAME_MIN_LENGTH = 4;
const NAME_MIN_WORDS = 2;
const NAME_MAX_WORDS = 4;

function isNameLine(line: string): boolean {
  const trimmed = line.trim().replace(/\s+/g, ' ');
  if (trimmed.length < NAME_MIN_LENGTH || trimmed.length > NAME_MAX_LENGTH) return false;
  // Letters and the punctuation names carry, and upper case: embossed and
  // printed names are, and a mixed-case line is a slogan or a bank's name.
  if (!/^[A-Z][A-Z.'\- ]*$/.test(trimmed)) return false;

  const words = trimmed.split(' ');
  if (words.length < NAME_MIN_WORDS || words.length > NAME_MAX_WORDS) return false;

  return words.every((word) => !NOT_A_NAME.has(word.replace(/[.'-]/g, '')));
}

/** The cardholder's name: the LAST line that looks like one — names sit low on a card, issuers high. */
function readHolderName(lines: string[]): string | undefined {
  const names = lines.filter(isNameLine);
  return names[names.length - 1]?.trim().replace(/\s+/g, ' ');
}

/**
 * Digits in one run that make a line look like part of a card number: half
 * the shortest one. Fewer is a date, a phone extension or a price; a run this
 * long on a card is its number, misread or cut short.
 */
export const CARD_DIGIT_RUN = 8;

/** Whether a line holds a run of at least CARD_DIGIT_RUN digits, gaps between groups allowed. */
function hasCardDigitRun(line: string): boolean {
  return (line.match(DIGIT_RUN) ?? []).some(
    (run) => run.replace(/\D/g, '').length >= CARD_DIGIT_RUN,
  );
}

// ---- Number groups, for voting across frames

/** A 4-4-4-4 number — Visa, Mastercard, mada — has this many groups. */
export const NUMBER_GROUPS = 4;
const GROUP_DIGITS = 4;
/** The digits a line may carry and still be a 16-digit number with a digit or so lost or doubled. */
const GROUPED_MIN_DIGITS = 12;
const GROUPED_MAX_DIGITS = 18;

/**
 * The groups of a 16-digit number one line shows, placed by position, even
 * when the whole number cannot be read.
 *
 * ML Kit rarely reads all sixteen embossed digits right in one frame, but it
 * reads most groups right in some frame: on a Redmi 8 `4263 5582` came back
 * clean in many frames while `0283 8315` came back merged and short a digit
 * (`0283815`, `028315`). Voting on each group separately (tallyCardScan)
 * assembles the number from frames none of which held all of it.
 *
 * Placing a group is the hard part, so it is done only where the line says
 * where it is:
 *
 *   - From the start: the first group must be whole (4 or 8 digits), so the
 *     line is known to begin at the number's start. Each whole group (4, or 8
 *     as two merged) is voted at its position. A broken group (3, 5, 7…)
 *     gets no vote but still moves the position on, by its size in groups.
 *   - The last group: whole groups are placed from the end. A broken last
 *     group that should span two positions votes its first four digits at
 *     the first and its last four at the last — a dropped digit is in one
 *     half, and the votes of other frames outnumber the half it spoiled.
 *   - One unbroken run votes all four groups when it is sixteen digits, and
 *     otherwise its first and last four.
 *
 * A line whose groups do not add up to four positions is not placed at all.
 */
function readNumberGroups(lines: string[]): (string | null)[] | undefined {
  for (const line of lines) {
    for (const run of line.match(DIGIT_RUN) ?? []) {
      const digitCount = run.replace(/\D/g, '').length;
      if (digitCount < GROUPED_MIN_DIGITS || digitCount > GROUPED_MAX_DIGITS) continue;
      const placed = placeGroups(run.split(GROUP_GAP));
      if (placed != null) return placed;
    }
  }
  return undefined;
}

/** The size, in groups, a run of digits most likely stands for. */
function span(group: string): number {
  return Math.max(1, Math.round(group.length / GROUP_DIGITS));
}

function placeGroups(groups: string[]): (string | null)[] | null {
  const placed: (string | null)[] = Array.from({ length: NUMBER_GROUPS }, () => null);
  const first = groups[0];
  const last = groups[groups.length - 1];

  if (groups.length === 1) {
    if (first.length === GROUP_DIGITS * NUMBER_GROUPS) {
      return Array.from({ length: NUMBER_GROUPS }, (_, i) =>
        first.slice(i * GROUP_DIGITS, (i + 1) * GROUP_DIGITS),
      );
    }
    placed[0] = first.slice(0, GROUP_DIGITS);
    placed[NUMBER_GROUPS - 1] = first.slice(-GROUP_DIGITS);
    return placed;
  }

  // The line must start where the number does.
  if (first.length % GROUP_DIGITS !== 0) return null;

  let position = 0;
  for (const group of groups.slice(0, -1)) {
    if (group.length % GROUP_DIGITS === 0) {
      for (let i = 0; i < group.length; i += GROUP_DIGITS) {
        if (position < NUMBER_GROUPS) placed[position] = group.slice(i, i + GROUP_DIGITS);
        position += 1;
      }
    } else {
      position += span(group);
    }
  }

  const remaining = NUMBER_GROUPS - position;
  if (remaining < 1 || remaining !== span(last)) return null;

  if (last.length === GROUP_DIGITS * remaining) {
    for (let i = 0; i < remaining; i += 1) {
      placed[position + i] = last.slice(i * GROUP_DIGITS, (i + 1) * GROUP_DIGITS);
    }
  } else if (remaining >= 2 && last.length > GROUP_DIGITS) {
    placed[position] = last.slice(0, GROUP_DIGITS);
    placed[NUMBER_GROUPS - 1] = last.slice(-GROUP_DIGITS);
  }

  return placed.some((group) => group != null) ? placed : null;
}

/** Everything one frame's lines say about a card. */
export function readCardText(lines: string[]): CardRead {
  const normalised = lines.map(normaliseDigits);

  const read: CardRead = {};
  const number = readNumber(normalised);
  const expiry = readExpiry(normalised);
  // Names are read from the lines as they came: the lookalike pass only ever
  // touches tokens with a digit in them, but a name never needs it.
  const holderName = readHolderName(lines);

  if (number != null) read.number = number;
  if (expiry != null) read.expiry = expiry;
  if (holderName != null) read.holderName = holderName;
  const numberGroups = readNumberGroups(normalised);
  if (numberGroups != null) read.numberGroups = numberGroups;
  // A name alone does not count: any two upper-case words pass for one.
  if (number != null || expiry != null || normalised.some(hasCardDigitRun)) read.seesCard = true;
  return read;
}

/**
 * A frame's read with the number the card digit model found in the same
 * frame (digits.ts), when it found one.
 *
 * The model's number wins over the text reader's: it was trained on card
 * numbers — embossed digits included, where the text reader misreads most —
 * and both have already passed Luhn, so they only disagree when one of them
 * misread in a way Luhn could not catch. Either way it is one frame's vote;
 * agreement across frames still decides. A frame with a model number shows a
 * card, whatever the text reader made of it.
 */
export function withDetectedNumber(read: CardRead, detected: string | undefined): CardRead {
  if (detected == null) return read;
  return { ...read, number: detected, seesCard: true };
}

// ---- Many frames

type Votes = Record<string, number>;

export type CardScanTally = {
  number: Votes;
  expiry: Votes;
  holderName: Votes;
  /** One set of votes per group position of a 4-4-4-4 number. */
  numberGroups: Votes[];
  /** Frames seen since the number settled, or null before it has. */
  framesSinceNumber: number | null;
};

export const EMPTY_CARD_SCAN_TALLY: CardScanTally = {
  number: {},
  expiry: {},
  holderName: {},
  numberGroups: Array.from({ length: NUMBER_GROUPS }, () => ({})),
  framesSinceNumber: null,
};

/** Times the same number must be read before it is believed. */
export const NUMBER_VOTES = 3;
/**
 * Times the same expiry or name must be read — and those reads must also be
 * more than half of all that field's reads (agreedLeader). Nothing checks them
 * the way Luhn checks the number, and the text recognizer misreads embossed
 * letters and digits a different way in nearly every frame: on an iPhone 14,
 * one embossed name came back as 76 different names in 150 frames.
 */
export const FIELD_VOTES = 3;
/** The furthest ahead, in years, a card's expiry can be: issuers print at most about ten. */
export const EXPIRY_MAX_YEARS = 10;
/**
 * Frames to keep looking for the expiry and the name once the number is in,
 * about two seconds at the scanner's rate. A card with no printed name, or a
 * name the recognizer cannot read, should not hold the user in front of the
 * camera — the confirm screen has a field for whatever is missing.
 */
export const GRACE_FRAMES = 8;

function vote(votes: Votes, value: string | undefined): Votes {
  return value == null ? votes : { ...votes, [value]: (votes[value] ?? 0) + 1 };
}

/** The value with the most votes, if it has at least `needed`. First seen wins a tie. */
function leader(votes: Votes, needed: number): string | undefined {
  let best: string | undefined;
  for (const [value, count] of Object.entries(votes)) {
    if (count >= needed && (best == null || count > votes[best])) best = value;
  }
  return best;
}

/**
 * The value with the most votes, if it has at least `needed` AND more than
 * half of all the votes. Two readings splitting the votes, or one among many
 * scattered misreads, is not agreement.
 */
function agreedLeader(votes: Votes, needed: number): string | undefined {
  const best = leader(votes, needed);
  if (best == null) return undefined;
  const total = Object.values(votes).reduce((sum, count) => sum + count, 0);
  return votes[best] * 2 > total ? best : undefined;
}

/**
 * Whether an `MM/YY` expiry is one a card in use could carry on `today`: not
 * before this month (a card is valid through its expiry month), and at most
 * EXPIRY_MAX_YEARS ahead. A misread that lands outside is not voted for.
 */
export function isPlausibleExpiry(expiry: string, today: Date): boolean {
  const match = /^(\d{2})\/(\d{2})$/.exec(expiry);
  if (match == null) return false;
  const month = Number(match[1]);
  if (month < 1 || month > 12) return false;
  const expires = (2000 + Number(match[2])) * 12 + (month - 1);
  const now = today.getFullYear() * 12 + today.getMonth();
  return expires >= now && expires <= now + EXPIRY_MAX_YEARS * 12;
}

/** Times a group must be read at its position before it is used to assemble a number. */
export const GROUP_VOTES = 2;

/**
 * The number the group votes make, once every position has a leader and the
 * joined digits pass Luhn and belong to a scheme; otherwise undefined. Luhn
 * is what stops four separately-voted groups from making a number no card
 * has: a wrong group passes it one time in ten, and the scheme check and the
 * NUMBER_VOTES it still needs as a number narrow that further.
 */
export function assembledNumber(groups: Votes[]): string | undefined {
  const leaders = groups.map((votes) => leader(votes, GROUP_VOTES));
  if (leaders.some((group) => group == null)) return undefined;
  const digits = leaders.join('');
  return isLuhnValid(digits) && detectCardBrand(digits) !== 'unknown' ? digits : undefined;
}

/**
 * One more frame's read, counted. Never mutates the tally it is given.
 * `today` decides which expiries are plausible; tests pass a fixed one.
 */
export function tallyCardScan(
  tally: CardScanTally,
  read: CardRead,
  today: Date = new Date(),
): CardScanTally {
  const numberGroups = tally.numberGroups.map((votes, position) =>
    vote(votes, read.numberGroups?.[position] ?? undefined),
  );
  // A frame that read no whole number but shows the card votes for the number
  // its groups and the earlier frames' have assembled, so a number no single
  // frame held still settles — on the same NUMBER_VOTES as a read one.
  const assembled =
    read.number == null && read.seesCard ? assembledNumber(numberGroups) : undefined;
  const number = vote(tally.number, read.number ?? assembled);
  const numberSettled = leader(number, NUMBER_VOTES) != null;

  return {
    number,
    expiry: vote(
      tally.expiry,
      read.expiry != null && isPlausibleExpiry(read.expiry, today) ? read.expiry : undefined,
    ),
    holderName: vote(tally.holderName, read.holderName),
    numberGroups,
    framesSinceNumber: !numberSettled
      ? null
      : tally.framesSinceNumber == null
        ? 0
        : tally.framesSinceNumber + 1,
  };
}

/**
 * The card, once the scan can stop; null while it should keep looking.
 *
 * It stops when the number has settled and either the expiry and the name
 * have too, or the grace frames have run out — and then carries whichever of
 * those two did settle, agreed on by most of their reads (agreedLeader).
 * Never without the number: a scan that cannot read the one thing the user
 * cannot skip has not done its job.
 */
export function settledCardScan(tally: CardScanTally): ScannedCard | null {
  const number = leader(tally.number, NUMBER_VOTES);
  if (number == null || tally.framesSinceNumber == null) return null;

  const expiry = agreedLeader(tally.expiry, FIELD_VOTES);
  const holderName = agreedLeader(tally.holderName, FIELD_VOTES);
  const complete = expiry != null && holderName != null;
  if (!complete && tally.framesSinceNumber < GRACE_FRAMES) return null;

  const card: ScannedCard = { number: formatCardNumber(cardDigits(number)) };
  if (expiry != null) card.expiry = expiry;
  if (holderName != null) card.holderName = holderName;
  return card;
}

/**
 * What the viewfinder tells the user while it looks, given the running tally
 * and the frame just read.
 *
 *   searching   the frame read nothing — no text, or none of it a card's.
 *               Whatever came before, the card is not in view now.
 *   analysing   the camera has a card's text (a long digit run, an expiry)
 *               but no frame has yielded a valid number from it yet — the
 *               card is found, the recognizer is still working its digits out.
 *   reading     a number has been read at least once — hold still while the
 *               votes come in and the expiry and the name are looked for.
 *
 * One read is enough to switch to reading: a Luhn-valid number in the frame
 * means a card is there, even before it is believed. An empty read drops
 * straight back to searching, from either of the others, so the label never
 * says it is reading a card that has left the frame. The votes are kept: the
 * card coming back picks up where it left off.
 */
export type CardScanPhase = 'searching' | 'analysing' | 'reading';

export function cardScanPhase(tally: CardScanTally, read: CardRead | null): CardScanPhase {
  if (read == null || Object.keys(read).length === 0) return 'searching';
  if (Object.keys(tally.number).length > 0) return 'reading';
  return read.seesCard ? 'analysing' : 'searching';
}

/**
 * How long the read card stays on the viewfinder before it is handed on: the
 * number, expiry and name drawn over the camera, as Wallet does, long enough
 * for the user to see what was read before the confirm screen covers it.
 */
export const CAPTURED_HOLD_MS = 1000;
