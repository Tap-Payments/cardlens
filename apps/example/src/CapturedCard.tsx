// What the scan read, drawn over the live camera for a moment before the
// result screen: the number across the middle, the name and the expiry below,
// where they sit on the card itself, on a scrim that darkens the camera so
// the white text reads. Set in a monospaced face, like the card's embossing.
// Wallet shows a scanned card the same way.
//
// It fades in; how long it stays is the scan screen's (CAPTURED_HOLD_MS).

import { useEffect, useState } from 'react';
import { Animated, Platform, StyleSheet, Text, View } from 'react-native';
import type { ScannedCard } from '@tap-payments/cardlens';

import { colors } from './theme';

/** Long enough to read as an arrival, short against the one-second hold. */
const FADE_MS = 200;
const MONO = Platform.select({ ios: 'Menlo', default: 'monospace' });

export function CapturedCard({ card }: { card: ScannedCard }) {
  const [opacity] = useState(() => new Animated.Value(0));

  useEffect(() => {
    Animated.timing(opacity, { toValue: 1, duration: FADE_MS, useNativeDriver: true }).start();
  }, [opacity]);

  return (
    <Animated.View style={[StyleSheet.absoluteFill, styles.scrim, { opacity }]}>
      {/* Card numbers read left to right in every language. */}
      <Text style={styles.number} numberOfLines={1} adjustsFontSizeToFit>
        {card.number}
      </Text>
      <View style={styles.bottomRow}>
        <Text style={[styles.small, styles.name]} numberOfLines={1}>
          {card.holderName ?? ''}
        </Text>
        {card.expiry != null ? <Text style={styles.small}>{card.expiry}</Text> : null}
      </View>
    </Animated.View>
  );
}

const styles = StyleSheet.create({
  scrim: {
    backgroundColor: colors.scrim,
    justifyContent: 'center',
    paddingHorizontal: 28,
    gap: 14,
  },
  number: {
    color: colors.onMedia,
    fontFamily: MONO,
    fontSize: 22,
    fontWeight: '600',
    writingDirection: 'ltr',
  },
  bottomRow: { flexDirection: 'row', alignItems: 'center', gap: 12 },
  name: { flex: 1 },
  small: { color: colors.onMedia, fontFamily: MONO, fontSize: 14 },
});
