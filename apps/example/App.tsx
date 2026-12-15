// The example: a capture screen and a result screen.
//
// Scan → the card is shown over the camera for a moment → the result screen
// lists what was read → "Scan again" returns to a fresh scan. Two screens
// only, so plain state picks between them; no navigation library needed.

import { useState } from 'react';
import { StatusBar } from 'expo-status-bar';
import { StyleSheet, View } from 'react-native';
import type { ScannedCard } from '@tap-payments/cardlens';

import { ResultScreen } from './src/ResultScreen';
import { ScanScreen } from './src/ScanScreen';
import { colors } from './src/theme';

export default function App() {
  const [card, setCard] = useState<ScannedCard | null>(null);

  return (
    // Both screens centre their content, clear of the notch and the home
    // indicator, so no safe-area insets are needed.
    <View style={styles.root}>
      {card == null ? (
        <ScanScreen onCaptured={setCard} />
      ) : (
        <ResultScreen card={card} onScanAgain={() => setCard(null)} />
      )}
      <StatusBar style="light" />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.background, paddingVertical: 48 },
});
