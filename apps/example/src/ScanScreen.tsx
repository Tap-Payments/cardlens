// The capture screen: a card-shaped viewfinder with the scanning indicator
// over it. When the frames agree on a card, it is drawn over the camera for
// CAPTURED_HOLD_MS, so the user sees what was read, and then handed to
// `onCaptured`, which moves to the result screen.
//
// The screen is unmounted while the result shows, so coming back mounts a
// fresh scanner with no votes: "Scan again" starts from nothing.

import { useEffect, useRef, useState } from 'react';
import { Linking, Pressable, StyleSheet, Text, View } from 'react-native';
import { useCameraPermissions } from 'expo-camera';
import {
  CAPTURED_HOLD_MS,
  CardlensView,
  type ScannedCard,
  useCardScanner,
} from '@tap-payments/cardlens';

import { ScanIndicator } from './ScanIndicator';
import { CARD_ASPECT_RATIO, colors } from './theme';

type Props = {
  onCaptured: (card: ScannedCard) => void;
};

export function ScanScreen({ onCaptured }: Props) {
  const [permission, requestPermission] = useCameraPermissions();
  const [torch, setTorch] = useState(false);
  const [frameHeight, setFrameHeight] = useState(0);
  const handoff = useRef<ReturnType<typeof setTimeout> | null>(null);

  const scanner = useCardScanner({
    // The card is already on screen (scanner.card); wait, then move on.
    onScanned: (card) => {
      handoff.current = setTimeout(() => {
        handoff.current = null;
        onCaptured(card);
      }, CAPTURED_HOLD_MS);
    },
  });

  // Leaving mid-hold (a Fast Refresh in development) must not fire later.
  useEffect(
    () => () => {
      if (handoff.current != null) clearTimeout(handoff.current);
    },
    [],
  );

  useEffect(() => {
    if (permission?.status === 'undetermined') void requestPermission();
  }, [permission?.status, requestPermission]);

  const denied = permission != null && permission.status === 'denied';

  return (
    <View style={styles.screen}>
      <View style={styles.header}>
        <Text style={styles.title}>Scan your card</Text>
        <Text style={styles.subtitle}>
          Hold the front of your card inside the frame. Everything is read on this phone.
        </Text>
      </View>

      <View
        style={styles.frame}
        onLayout={(event) => setFrameHeight(event.nativeEvent.layout.height)}
      >
        {permission?.granted ? (
          <>
            <CardlensView
              style={StyleSheet.absoluteFill}
              detectsDigits
              torch={torch}
              {...scanner.scannerProps}
            />
            <ScanIndicator
              frameHeight={frameHeight}
              phase={scanner.phase}
              captured={scanner.card}
            />
          </>
        ) : denied ? (
          <View style={styles.denied}>
            <Text style={styles.deniedText}>Camera access is off for this app.</Text>
            <Pressable style={styles.linkButton} onPress={() => void Linking.openSettings()}>
              <Text style={styles.linkText}>Open Settings</Text>
            </Pressable>
          </View>
        ) : null}
      </View>

      {permission?.granted ? (
        <Pressable
          style={({ pressed }) => [
            styles.torch,
            torch && styles.torchOn,
            pressed && styles.pressed,
          ]}
          onPress={() => setTorch((on) => !on)}
          accessibilityRole="switch"
          accessibilityState={{ checked: torch }}
        >
          <Text style={[styles.torchText, torch && styles.torchTextOn]}>
            {torch ? 'Torch on' : 'Torch off'}
          </Text>
        </Pressable>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  screen: {
    flex: 1,
    justifyContent: 'center',
    paddingHorizontal: 20,
    gap: 28,
  },
  header: { gap: 8 },
  title: { color: colors.text, fontSize: 28, fontWeight: '700' },
  subtitle: { color: colors.textMuted, fontSize: 15, lineHeight: 21 },
  frame: {
    width: '100%',
    aspectRatio: CARD_ASPECT_RATIO,
    borderRadius: 16,
    overflow: 'hidden',
    backgroundColor: colors.surface,
  },
  denied: { flex: 1, alignItems: 'center', justifyContent: 'center', gap: 12, padding: 24 },
  deniedText: { color: colors.text, fontSize: 15, textAlign: 'center' },
  linkButton: { paddingHorizontal: 14, paddingVertical: 8 },
  linkText: { color: colors.brand, fontSize: 15, fontWeight: '600' },
  torch: {
    alignSelf: 'center',
    paddingHorizontal: 18,
    paddingVertical: 10,
    borderRadius: 22,
    borderWidth: 1,
    borderColor: colors.border,
  },
  torchOn: { backgroundColor: colors.brand, borderColor: colors.brand },
  torchText: { color: colors.text, fontSize: 15, fontWeight: '600' },
  torchTextOn: { color: colors.onMedia },
  pressed: { opacity: 0.7 },
});
