// The cases live in fixtures/card.json, where CardlensKit's Swift tests read
// them too, so card.ts and Card.swift are held to the same answers.

import { readFileSync } from 'node:fs';

import { describe, expect, it } from 'vitest';

import { type CardBrand, detectCardBrand, formatCardNumber, isLuhnValid } from './card';

type Case<Input, Expected> = { name: string; input: Input; expected: Expected };

type CardFixtures = {
  formatCardNumber: Case<string, string>[];
  detectCardBrand: Case<string, CardBrand>[];
  isLuhnValid: Case<string, boolean>[];
};

const fixtures = JSON.parse(
  readFileSync(new URL('../fixtures/card.json', import.meta.url), 'utf8'),
) as CardFixtures;

describe('formatCardNumber', () => {
  it.each(fixtures.formatCardNumber)('$name', ({ input, expected }) => {
    expect(formatCardNumber(input)).toBe(expected);
  });
});

describe('detectCardBrand', () => {
  it.each(fixtures.detectCardBrand)('$name', ({ input, expected }) => {
    expect(detectCardBrand(input)).toBe(expected);
  });
});

describe('isLuhnValid', () => {
  it.each(fixtures.isLuhnValid)('$name', ({ input, expected }) => {
    expect(isLuhnValid(input)).toBe(expected);
  });
});
