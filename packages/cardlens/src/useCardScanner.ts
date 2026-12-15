// Turns the frames a CardlensView reads into one card.
//
// Every frame is read (cardlens-core: readCardDigits, readCardText) and
// counted (tallyCardScan). Once enough frames agree (settledCardScan), the
// scan stops reading and hands the card on. What happens next — a haptic,
// showing the card over the camera, moving to a confirm screen — is the
// app's. Call `reset()` to scan again.
//
// The hook only holds the running tally and calls the pure functions; every
// decision is in cardlens-core, with its tests.

import { useRef, useState } from 'react';
import type { NativeSyntheticEvent } from 'react-native';
import {
  type CardScanPhase,
  cardScanPhase,
  EMPTY_CARD_SCAN_TALLY,
  readCardDigits,
  readCardText,
  type ScannedCard,
  settledCardScan,
  tallyCardScan,
  withDetectedNumber,
} from 'cardlens-core';

import type { CardlensViewProps, FrameReadEvent } from './types';

export type UseCardScannerOptions = {
  /** Fires once per scan, with the card the frames agreed on. */
  onScanned?: (card: ScannedCard) => void;
  /** True stops reading, for example while another screen covers the scanner. */
  paused?: boolean;
};

export type CardScanner = {
  /** What the viewfinder should tell the user: searching, analysing or reading. */
  phase: CardScanPhase;
  /** The card, once the scan has settled; null while it is still looking. */
  card: ScannedCard | null;
  /** Forget the card and every vote, and start reading again. */
  reset: () => void;
  /** Spread onto the CardlensView. */
  scannerProps: Pick<CardlensViewProps, 'active' | 'onFrameRead'>;
};

export function useCardScanner({
  onScanned,
  paused = false,
}: UseCardScannerOptions = {}): CardScanner {
  // A ref, not state: it changes on every frame and nothing renders from it.
  // Written only in the event handler and reset(), never during render.
  const tally = useRef(EMPTY_CARD_SCAN_TALLY);
  // State, unlike the tally, because it renders — and it changes at most a
  // few times a scan, so the per-frame set is a no-op React bails out of.
  const [phase, setPhase] = useState<CardScanPhase>('searching');
  const [card, setCard] = useState<ScannedCard | null>(null);

  const onFrameRead = (event: NativeSyntheticEvent<FrameReadEvent>) => {
    if (paused || card != null) return;

    // `digits` is empty unless the view runs the card digit model.
    const detected = readCardDigits(event.nativeEvent.digits ?? []);
    const read = withDetectedNumber(readCardText(event.nativeEvent.lines), detected);
    tally.current = tallyCardScan(tally.current, read);
    const settled = settledCardScan(tally.current);

    setPhase(settled == null ? cardScanPhase(tally.current, read) : 'reading');
    if (settled == null) return;

    setCard(settled);
    onScanned?.(settled);
  };

  const reset = () => {
    tally.current = EMPTY_CARD_SCAN_TALLY;
    setPhase('searching');
    setCard(null);
  };

  return {
    phase,
    card,
    reset,
    // Reading stops once a card has settled, so a late frame cannot fire
    // onScanned twice.
    scannerProps: { active: !paused && card == null, onFrameRead },
  };
}
