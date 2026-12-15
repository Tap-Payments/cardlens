// A live back-camera preview that reads what is in front of it, on device:
// Vision on iOS, ML Kit's bundled Latin recognizer on Android, and, with
// `detectsDigits`, a model trained on card numbers on both.
//
// Plumbing only: it emits the lines it read, in reading order, and the
// model's candidate digit boxes, on every frame, with none when it saw
// nothing. It knows nothing about what either means; `useCardScanner` (or
// `cardlens-core` directly) turns frames into a card. Only what is inside the
// view's own bounds is read: the preview fills the view, so the camera sees
// more than it shows.
//
// Mount it once camera permission is granted; it does not ask. It stops the
// camera on its own while another screen covers it. With no camera (the iOS
// simulator) it draws nothing.

import { requireNativeView } from 'expo';

import type { CardlensViewProps } from './types';

const NativeCardlensView = requireNativeView<CardlensViewProps>('Cardlens');

export function CardlensView(props: CardlensViewProps) {
  return <NativeCardlensView {...props} />;
}

CardlensView.displayName = 'CardlensView';
