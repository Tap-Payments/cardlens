// What the viewfinder draws over the live camera, so the frame reads as
// "scanning" rather than as a still video. Three parts:
//
//   - Corner brackets marking where the card goes. They turn faintly
//     purple once the camera sees a card's text, and fully once a number has
//     been read, so the user sees the card was found.
//   - A line that sweeps down and back while the scanner is looking. It is
//     hidden under Reduce Motion; the label still says what is happening.
//   - A label at the bottom of the frame: looking for a card, found one and
//     working its text out, or has its number and needs the user to hold
//     still. VoiceOver reads each change aloud.
//
// Once the card is read, the brackets stay purple, the line stops, the label
// says "Card read", and CapturedCard draws what was read over the camera.

import { useEffect, useRef, useState } from 'react';
import { AccessibilityInfo, Animated, Easing, StyleSheet, Text, View } from 'react-native';
import type { CardScanPhase, ScannedCard } from '@tap-payments/cardlens';

import { CapturedCard } from './CapturedCard';
import { colors } from './theme';

/** One pass of the line from the top of the frame to the bottom. */
const SWEEP_MS = 1600;
const CORNER_ARM = 28;
const CORNER_STROKE = 3;
/** How far the brackets and the line sit in from the frame's rounded edge. */
const INSET = 12;
const LINE_HEIGHT = 2;

const LABEL: Record<CardScanPhase | 'captured', string> = {
  searching: 'Looking for your card',
  analysing: 'Card found, analysing the details',
  reading: 'Hold still, reading your card',
  captured: 'Card read',
};

type Corner = 'topStart' | 'topEnd' | 'bottomStart' | 'bottomEnd';
const CORNERS: Corner[] = ['topStart', 'topEnd', 'bottomStart', 'bottomEnd'];

type Props = {
  /** The viewfinder's measured height; the line sweeps across it. */
  frameHeight: number;
  phase: CardScanPhase;
  /** The card once it has been read, drawn over the camera; null while scanning. */
  captured: ScannedCard | null;
};

export function ScanIndicator({ frameHeight, phase, captured }: Props) {
  const reduceMotion = useReduceMotion();
  const [progress] = useState(() => new Animated.Value(0));
  const sweeping = !reduceMotion && captured == null && frameHeight > 0;
  const found = captured != null || phase === 'reading';
  const analysing = captured == null && phase === 'analysing';
  const label = LABEL[captured != null ? 'captured' : phase];

  useEffect(() => {
    if (!sweeping) return;
    progress.setValue(0);
    const sweep = Animated.loop(
      Animated.sequence([
        Animated.timing(progress, {
          toValue: 1,
          duration: SWEEP_MS,
          easing: Easing.inOut(Easing.ease),
          useNativeDriver: true,
        }),
        Animated.timing(progress, {
          toValue: 0,
          duration: SWEEP_MS,
          easing: Easing.inOut(Easing.ease),
          useNativeDriver: true,
        }),
      ]),
    );
    sweep.start();
    return () => sweep.stop();
  }, [sweeping, progress]);

  const travel = Math.max(0, frameHeight - INSET * 2 - LINE_HEIGHT);
  const translateY = progress.interpolate({ inputRange: [0, 1], outputRange: [0, travel] });

  return (
    <View style={StyleSheet.absoluteFill} pointerEvents="none">
      {/* Under the brackets and the label, so the scrim does not dim them. */}
      {captured != null ? <CapturedCard card={captured} /> : null}

      {CORNERS.map((corner) => (
        <View
          key={corner}
          style={[
            styles.corner,
            styles[corner],
            analysing && styles.cornerAnalysing,
            found && styles.cornerFound,
          ]}
        />
      ))}

      {sweeping ? (
        <Animated.View
          style={[styles.line, found && styles.lineFound, { transform: [{ translateY }] }]}
        />
      ) : null}

      <View style={styles.labelRow} accessibilityLiveRegion="polite">
        <View style={styles.pill}>
          <Text style={styles.label}>{label}</Text>
        </View>
      </View>
    </View>
  );
}

function useReduceMotion() {
  const [reduce, setReduce] = useState(false);
  const mounted = useRef(true);
  useEffect(() => {
    mounted.current = true;
    void AccessibilityInfo.isReduceMotionEnabled().then((on) => {
      if (mounted.current) setReduce(on);
    });
    const subscription = AccessibilityInfo.addEventListener('reduceMotionChanged', setReduce);
    return () => {
      mounted.current = false;
      subscription.remove();
    };
  }, []);
  return reduce;
}

const styles = StyleSheet.create({
  corner: {
    position: 'absolute',
    width: CORNER_ARM,
    height: CORNER_ARM,
    borderColor: colors.onMedia,
  },
  // Half-way between idle white and found purple: the card is seen, not yet read.
  cornerAnalysing: { borderColor: colors.brand, opacity: 0.5 },
  cornerFound: { borderColor: colors.brand, opacity: 1 },
  topStart: {
    top: INSET,
    start: INSET,
    borderTopWidth: CORNER_STROKE,
    borderStartWidth: CORNER_STROKE,
    borderTopStartRadius: 8,
  },
  topEnd: {
    top: INSET,
    end: INSET,
    borderTopWidth: CORNER_STROKE,
    borderEndWidth: CORNER_STROKE,
    borderTopEndRadius: 8,
  },
  bottomStart: {
    bottom: INSET,
    start: INSET,
    borderBottomWidth: CORNER_STROKE,
    borderStartWidth: CORNER_STROKE,
    borderBottomStartRadius: 8,
  },
  bottomEnd: {
    bottom: INSET,
    end: INSET,
    borderBottomWidth: CORNER_STROKE,
    borderEndWidth: CORNER_STROKE,
    borderBottomEndRadius: 8,
  },
  line: {
    position: 'absolute',
    top: INSET,
    start: INSET * 2,
    end: INSET * 2,
    height: LINE_HEIGHT,
    borderRadius: LINE_HEIGHT,
    backgroundColor: colors.onMedia,
    opacity: 0.8,
  },
  lineFound: { backgroundColor: colors.brand },
  labelRow: {
    position: 'absolute',
    start: 0,
    end: 0,
    bottom: INSET,
    alignItems: 'center',
  },
  pill: {
    backgroundColor: colors.pill,
    borderRadius: 16,
    paddingHorizontal: 12,
    paddingVertical: 4,
  },
  label: { color: colors.onMedia, fontSize: 13, fontWeight: '500' },
});
