// The second screen: what the scan captured, on a drawn card, with each
// field listed below it, and a button that goes back to the camera for
// another scan.

import { useEffect, useState } from 'react';
import { Animated, Platform, Pressable, StyleSheet, Text, View } from 'react-native';
import type { ScannedCard } from '@tap-payments/cardlens';

import { CARD_ASPECT_RATIO, colors } from './theme';

const MONO = Platform.select({ ios: 'Menlo', default: 'monospace' });
const ENTER_MS = 280;

type Props = {
  card: ScannedCard;
  onScanAgain: () => void;
};

export function ResultScreen({ card, onScanAgain }: Props) {
  const [enter] = useState(() => new Animated.Value(0));

  useEffect(() => {
    Animated.timing(enter, { toValue: 1, duration: ENTER_MS, useNativeDriver: true }).start();
  }, [enter]);

  const rise = enter.interpolate({ inputRange: [0, 1], outputRange: [16, 0] });

  return (
    <Animated.View style={[styles.screen, { opacity: enter, transform: [{ translateY: rise }] }]}>
      <View style={styles.header}>
        <Text style={styles.check}>✓</Text>
        <Text style={styles.title}>Card captured</Text>
        <Text style={styles.subtitle}>Check the details before using them.</Text>
      </View>

      <View style={styles.card}>
        <Text style={styles.cardNumber} numberOfLines={1} adjustsFontSizeToFit>
          {card.number}
        </Text>
        <View style={styles.cardBottom}>
          <Text style={[styles.cardSmall, styles.cardName]} numberOfLines={1}>
            {card.holderName ?? ''}
          </Text>
          <Text style={styles.cardSmall}>{card.expiry ?? ''}</Text>
        </View>
      </View>

      <View style={styles.fields}>
        <Field label="Card number" value={card.number} mono />
        <Field label="Expiry date" value={card.expiry} mono />
        <Field label="Cardholder name" value={card.holderName} last />
      </View>

      <Pressable
        style={({ pressed }) => [styles.button, pressed && styles.pressed]}
        onPress={onScanAgain}
        accessibilityRole="button"
      >
        <Text style={styles.buttonText}>Scan again</Text>
      </Pressable>
    </Animated.View>
  );
}

function Field({
  label,
  value,
  mono = false,
  last = false,
}: {
  label: string;
  value: string | undefined;
  mono?: boolean;
  last?: boolean;
}) {
  return (
    <View style={[styles.field, !last && styles.fieldDivider]}>
      <Text style={styles.fieldLabel}>{label}</Text>
      <Text style={[styles.fieldValue, mono && styles.mono, value == null && styles.missing]}>
        {value ?? 'Not read'}
      </Text>
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, justifyContent: 'center', paddingHorizontal: 20, gap: 24 },
  header: { alignItems: 'center', gap: 6 },
  check: {
    color: colors.onMedia,
    backgroundColor: colors.brand,
    width: 44,
    height: 44,
    borderRadius: 22,
    overflow: 'hidden',
    textAlign: 'center',
    lineHeight: 44,
    fontSize: 22,
    fontWeight: '700',
    marginBottom: 6,
  },
  title: { color: colors.text, fontSize: 26, fontWeight: '700' },
  subtitle: { color: colors.textMuted, fontSize: 15 },
  card: {
    width: '100%',
    aspectRatio: CARD_ASPECT_RATIO,
    borderRadius: 16,
    backgroundColor: colors.brand,
    padding: 22,
    justifyContent: 'flex-end',
    gap: 14,
  },
  cardNumber: { color: colors.onMedia, fontFamily: MONO, fontSize: 22, fontWeight: '600' },
  cardBottom: { flexDirection: 'row', alignItems: 'center', gap: 12 },
  cardName: { flex: 1 },
  cardSmall: { color: colors.onMedia, fontFamily: MONO, fontSize: 14 },
  fields: {
    backgroundColor: colors.surface,
    borderRadius: 14,
    paddingHorizontal: 16,
  },
  field: { paddingVertical: 12, gap: 4 },
  fieldDivider: { borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: colors.border },
  fieldLabel: { color: colors.textMuted, fontSize: 13 },
  fieldValue: { color: colors.text, fontSize: 17 },
  mono: { fontFamily: MONO },
  missing: { color: colors.textMuted, fontStyle: 'italic' },
  button: {
    backgroundColor: colors.brand,
    borderRadius: 14,
    paddingVertical: 15,
    alignItems: 'center',
  },
  buttonText: { color: colors.onMedia, fontSize: 17, fontWeight: '600' },
  pressed: { opacity: 0.8 },
});
