// What a card number is: its length, its grouping, its scheme, and the Luhn
// checksum every payment card number carries. Pure functions over text.

/** ISO/IEC 7812: a PAN is 8–19 digits; every major scheme issues 13 or more. */
export const PAN_MIN_DIGITS = 13;
export const PAN_MAX_DIGITS = 19;

const PAN_GROUP = 4;

/**
 * The schemes recognised from a number's leading digits. mada is not one of
 * them: it is identified by a BIN table, not a prefix.
 */
export type CardBrand = 'visa' | 'mastercard' | 'amex' | 'unknown';

/** Only the digits, capped at the longest PAN. */
export function cardDigits(text: string): string {
  return text.replace(/\D/g, '').slice(0, PAN_MAX_DIGITS);
}

/** `1234 5678 1234 5678`: groups of four, whatever the scheme. Idempotent. */
export function formatCardNumber(text: string): string {
  return cardDigits(text).replace(new RegExp(`(\\d{${PAN_GROUP}})(?=\\d)`, 'g'), '$1 ');
}

/** The scheme a number belongs to, from its leading digits, as far as they go. */
export function detectCardBrand(text: string): CardBrand {
  const digits = cardDigits(text);

  if (digits.startsWith('4')) return 'visa';
  if (/^3[47]/.test(digits)) return 'amex';
  if (/^5[1-5]/.test(digits)) return 'mastercard';
  if (digits.length >= 4) {
    const prefix = Number(digits.slice(0, 4));
    if (prefix >= 2221 && prefix <= 2720) return 'mastercard';
  }

  return 'unknown';
}

/** Luhn check, over digits only. Length is the caller's to check. */
export function isLuhnValid(digits: string): boolean {
  let sum = 0;
  let double = false;

  for (let i = digits.length - 1; i >= 0; i -= 1) {
    let digit = Number(digits[i]);
    if (double) {
      digit *= 2;
      if (digit > 9) digit -= 9;
    }
    sum += digit;
    double = !double;
  }

  return digits.length > 0 && sum % 10 === 0;
}
