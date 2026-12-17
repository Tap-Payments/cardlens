<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/tap-payments/cardlens/main/docs/assets/logo/dark-mode-logo.svg" />
    <source media="(prefers-color-scheme: light)" srcset="https://raw.githubusercontent.com/tap-payments/cardlens/main/docs/assets/logo/white-mode-logo.svg" />
    <img src="https://raw.githubusercontent.com/tap-payments/cardlens/main/docs/assets/logo/white-mode-logo.svg" alt="CardLens" width="520" />
  </picture>
</p>

<p align="center">
  <b>On-device payment card scanning for React Native and Expo.</b><br />
  Point the camera at a card and get back its number, expiry and cardholder name.<br />
  It needs no network, API key or vendor account, and you draw your own UI over the camera.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-16.4%2B-000000?style=for-the-badge&logo=apple&logoColor=white" alt="iOS 16.4+" />
  <img src="https://img.shields.io/badge/Android-7.0%2B%20(API%2024)-3DDC84?style=for-the-badge&logo=android&logoColor=white" alt="Android 7.0+" />
  <img src="https://img.shields.io/badge/Expo-SDK%2058-000020?style=for-the-badge&logo=expo&logoColor=white" alt="Expo SDK 58" />
  <img src="https://img.shields.io/badge/TypeScript-strict-3178C6?style=for-the-badge&logo=typescript&logoColor=white" alt="TypeScript" />
</p>

<p align="center">
  <img src="https://img.shields.io/badge/license-MIT-8B5CF6?style=flat-square" alt="MIT licence" />
  <img src="https://img.shields.io/badge/on--device-no%20network-8B5CF6?style=flat-square&logo=shield&logoColor=white" alt="On device" />
  <img src="https://img.shields.io/badge/tests-128%20passing-22C55E?style=flat-square&logo=vitest&logoColor=white" alt="128 tests passing" />
  <img src="https://img.shields.io/badge/status-experimental-F59E0B?style=flat-square" alt="Experimental" />
  <a href="https://www.npmjs.com/package/@tap-payments/cardlens"><img src="https://img.shields.io/npm/v/@tap-payments/cardlens?style=flat-square&logo=npm&color=CB3837" alt="npm version" /></a>
</p>

<p align="center">
  <a href="https://github.com/tap-payments/cardlens/raw/main/docs/assets/demo.mp4">
    <img src="https://raw.githubusercontent.com/tap-payments/cardlens/main/docs/assets/demo.gif" alt="The example app scanning a test card: the brackets turn purple, the card's number, expiry and name appear over the camera, then the result screen lists them" width="280" />
  </a>
  <br />
  <sub>The <a href="https://github.com/tap-payments/cardlens/tree/main/apps/example">example app</a> on an iPhone 14, scanning a test card shown on a screen. <a href="https://github.com/tap-payments/cardlens/raw/main/docs/assets/demo.mp4">Watch as MP4</a>.</sub>
</p>

```tsx
const scanner = useCardScanner({ onScanned: (card) => save(card) });

<CardlensView style={{ aspectRatio: 1.586 }} {...scanner.scannerProps} />;
// card → { number: '4263558202838315', expiry: '08/29', holderName: 'JANE A DOE' }
```

> 🧪 **Experimental.** CardLens is published on npm, but it isn't ready for
> production yet: its accuracy hasn't been measured, it hasn't been confirmed
> on an Android phone, and the API may change between 0.x versions. Try it,
> report what you find, and test it on your own cards before you ship it.
>
> The JavaScript side is complete and covered by 128 unit tests. On iOS the
> example app builds and scans real cards on an iPhone. On Android it builds
> and runs, but scanning a real card on an Android phone hasn't been confirmed
> yet.

## 🗂️ Contents

- 💳 [What it is](#-what-it-is)
- 📦 [Installation](#-installation)
- 🚀 [Usage](#-usage)
- 🍎 [Plain iOS apps (CardlensKit)](#-plain-ios-apps-cardlenskit)
- ⚙️ [How it works](#-how-it-works)
- 💡 [Why use it](#-why-use-it)
- ✨ [What makes it stand out](#-what-makes-it-stand-out)
- 📊 [Comparison and trade-offs](#-comparison-and-trade-offs)
- 🧩 [API](#-api)
- 🙏 [Credits](#-credits)
- 🛠️ [Contributing](#-contributing)

## 💳 What it is

A card scanner in two parts:

- **`CardlensView`** is a native camera view (Swift on iOS, Kotlin on Android).
  On every frame it runs two readers and reports what they saw.
- **`useCardScanner()`** is a hook that turns those frames into one card. It
  waits until several frames agree, then hands you
  `{ number, expiry?, holderName? }`.

It's an [Expo module](https://docs.expo.dev/modules/overview/). It works in
Expo apps with a development build, and in bare React Native apps that have
Expo modules installed. An iOS app without React Native can use the same
camera and card rules as a Swift library: see
[Plain iOS apps](#-plain-ios-apps-cardlenskit).

## 📦 Installation

```bash
npm install @tap-payments/cardlens
```

<details>
<summary>Other package managers</summary>

```bash
yarn add @tap-payments/cardlens
pnpm add @tap-payments/cardlens
bun add @tap-payments/cardlens
```

</details>

In an Expo project you can use `npx expo install @tap-payments/cardlens`
instead. It runs your package manager for you and picks the version that
matches your Expo SDK.

Then rebuild the native app (`npx expo run:ios` or `npx expo run:android`).
Expo Go can't load the package because it contains native code. In a bare
React Native app, run `npx install-expo-modules` once first.

The package doesn't ask for camera permission itself. Add the usage string,
then request permission in your app, for example with `expo-camera`:

```json
{
  "expo": {
    "ios": { "infoPlist": { "NSCameraUsageDescription": "Scan your card" } },
    "android": { "permissions": ["android.permission.CAMERA"] }
  }
}
```

## 🚀 Usage

```tsx
import { Text } from 'react-native';
import { useCameraPermissions } from 'expo-camera';
import { CardlensView, useCardScanner } from '@tap-payments/cardlens';

const HINT = {
  searching: 'Point the camera at your card',
  analysing: 'Card found, analysing the details',
  reading: 'Hold still, reading your card',
};

function ScanCard({ onDone }) {
  const [permission] = useCameraPermissions();
  const scanner = useCardScanner({ onScanned: onDone });

  if (!permission?.granted) return null;

  return (
    <>
      <CardlensView style={{ aspectRatio: 1.586 }} {...scanner.scannerProps} />
      <Text>{HINT[scanner.phase]}</Text>
    </>
  );
}
```

- The view reads only what's inside its own bounds, so its size and shape
  are your viewfinder.
- `phase` drives your hint text. To scan another card, call
  `scanner.reset()`.
- Scanning needs a physical device: the iOS simulator has no camera.

## 🍎 Plain iOS apps (CardlensKit)

The iOS camera and the card rules are also a Swift library, **CardlensKit**,
for an iOS app with no React Native in it. It's the same code the package
runs on iOS: the camera is the same Swift file, and the card rules are a Swift
port of the TypeScript, held to the same answers by the same test cases.

It needs iOS 15 or later. It reads with Apple's text recognizer and the
card digit model (`CardlensCameraView.detectsDigits`, on by default),
which reads raised (embossed) numbers Apple's text recognizer misreads.

**Swift Package Manager.** In Xcode, choose File → Add Package Dependencies
and enter `https://github.com/tap-payments/cardlens`, or in
`Package.swift`:

```swift
.package(url: "https://github.com/tap-payments/cardlens.git", from: "0.1.0"),

// in your target's dependencies:
.product(name: "CardlensKit", package: "cardlens"),
```

CardlensKit installs with Swift Package Manager only: it isn't on the
CocoaPods trunk, which stopped taking new pods on 2 December 2026.

Like the package, it doesn't ask for camera permission. Add
`NSCameraUsageDescription` to your `Info.plist`, and get access with
`AVCaptureDevice.requestAccess(for: .video)` before you show the camera.

```swift
import CardlensKit
import UIKit

final class ScanCardViewController: UIViewController {
  var onScanned: ((ScannedCard) -> Void)?

  private let camera = CardlensCameraView(frame: .zero)
  private let scanner = CardScanner()

  override func viewDidLoad() {
    super.viewDidLoad()
    camera.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(camera)
    NSLayoutConstraint.activate([
      camera.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
      camera.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
      camera.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      camera.heightAnchor.constraint(equalTo: camera.widthAnchor, multiplier: 1 / 1.586),
    ])

    camera.onFrameRead = { [weak self] frame in
      guard let self, let card = self.scanner.read(frame) else { return }
      self.camera.isActive = false
      self.onScanned?(card) // card.number "4263 5582 0283 8315", card.expiry "08/29"
    }
  }
}
```

- As in React Native, the camera reads only what's inside its own bounds, so
  its frame is your viewfinder.
- `scanner.phase` is `.searching`, `.analysing` or `.reading`, for your
  hint. To scan another card, call `scanner.reset()` and set
  `camera.isActive = true`.
- `CardScanner.capturedHold` (1 second) is how long the package's example
  shows the read card before using it, if you want the same pause.

| Type                 | What it gives you                                                                                                                  |
| -------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| `CardlensCameraView` | A `UIView`. `onFrameRead` (on the main queue), `isActive`, `isTorchOn`. It stops the camera on its own while it's out of a window. |
| `CardScanner`        | `read(_ frame:) -> ScannedCard?`, `phase`, `card`, `reset()`, and `CardScanner.capturedHold`. Use it from one queue.               |
| `ScannedCard`        | `number`, grouped in fours; `expiry` as `MM/YY`; `holderName`. The last two are `nil` when they weren't read.                      |

## ⚙️ How it works

No single camera frame is trusted. Every frame goes through **two readers**,
and a value is accepted only once **several frames agree**.

<!-- github-only:start -->

```mermaid
flowchart LR
    CAM[Back camera] --> CROP[Crop to the visible view]
    CROP --> TXT["Text recognizer<br/>Vision on iOS, ML Kit on Android"]
    CROP --> SSD["Card digit model<br/>SSD-OCR, 1.6 MB"]
    TXT -->|lines| READ[Read one frame]
    SSD -->|digit boxes| READ
    READ -->|"number, expiry, name, groups"| VOTE[Count votes across frames]
    VOTE -->|enough frames agree| CARD["{ number, expiry, holderName }"]

    subgraph Native ["Native: Swift / Kotlin"]
      CAM
      CROP
      TXT
      SSD
    end
    subgraph Core ["cardlens-core: TypeScript"]
      READ
      VOTE
    end
```

<!-- github-only:end -->
<!-- npm-only

```text
┌─ Native: Swift / Kotlin ─────────────────────────────────────┐
│                                                              │
│ Back camera ──▶ Crop to the ──┬──▶ Text recognizer           │
│                 visible view  │    Vision on iOS,            │
│                               │    ML Kit on Android         │
│                               │                              │
│                               └──▶ Card digit model          │
│                                    SSD-OCR, 1.6 MB           │
│                                                              │
└──────────────────────────────────────────────────────────────┘
               │ lines and digit boxes, every frame
               ▼
┌─ cardlens-core: TypeScript ──────────────────────────────────┐
│                                                              │
│ Read one frame ──▶ number, expiry, name, groups              │
│                               │                              │
│                               ▼                              │
│                    Count votes across frames                 │
│                                                              │
└──────────────────────────────────────────────────────────────┘
               │ enough frames agree
               ▼
     { number, expiry, holderName }
```

-->

1. 📷 **Capture.** The back camera runs at 1080p, and each frame is cropped to
   what the user sees. On Android the view zooms in, so the card is held far
   enough away for autofocus to lock.
2. 👓 **Two readers.** The **card digit model**, a small network trained only
   on card numbers, reads the number, including raised (embossed) digits. The
   phone's **text recognizer** reads the expiry and the name, and the number
   as a backup.
3. 🔍 **Reading one frame.**
   - **Number:** 13–19 digits that pass the Luhn checksum, after mapping
     letters OCR mistakes for digits (`O → 0`, `B → 8`).
   - **Expiry:** `MM/YY`; when a card prints two dates, the later one wins.
   - **Name:** an upper-case line of 2–4 words with no stop-list word
     (`VALID`, `VISA`, …).
   - **Number groups:** each 4-digit group, recorded with its position.
4. 🗳️ **Agreement across frames.** The number needs 3 matching frames, and
   each number group 2 at its position. When no frame reads the whole number,
   the best-voted group at each position is joined, and the result must pass
   Luhn. The expiry and the name have no checksum, so each needs 3 matching
   frames that are also more than half of its reads, and an expiry must be
   between this month and ten years ahead. The scan stops once the number has
   settled and either the expiry and name have too, or about two seconds have
   passed. An expiry or a name that never agreed is left out: an empty field
   beats a wrong one.

One scan, frame by frame:

| Frame | What was read                                                        | Then                          |
| ----- | -------------------------------------------------------------------- | ----------------------------- |
| 1     | text: `08/29`                                                        |                               |
| 2     | text: `4263 5582 0283 831` and `08/29`                               | groups 1–3 at one vote        |
| 3     | model: `4263558202838315`; text: `08/29`                             | expiry settled at three votes |
| 4     | model: the number; text: `JANE A DOE`                                |                               |
| 5     | text: the number and `JANE A DOE` (the model missed a blurred frame) | number settled at three votes |
| 6     | model: the number; text: `JANE A DOE`                                | name settled, scan done       |

The native code only captures frames and runs the readers. Every decision
lives in `cardlens-core`, plain TypeScript bundled into the package, so both
platforms behave the same and the logic is unit-tested without a device.
[docs/how-it-works.md](docs/how-it-works.md) covers it in full.

## 💡 Why use it

- 🔒 **Private by design.** Card data never leaves the phone: no network, no API
  key, no account. Frames are discarded after reading, and release builds
  never log card data.
- 🆓 **Free and open.** MIT-licensed, with no per-scan fees, licence keys or
  vendor approval.
- 🎨 **Your UI, your flow.** It's a view, not a full-screen modal. You choose the
  frame, the copy, the language, the layout direction, the haptics, and what
  happens after the scan.
- 📱 **Both platforms, one behaviour.** iOS and Android use the same two readers,
  the same votes and the same stopping rule.
- ✅ **Checked before it's returned.** A number is returned only once it passes
  Luhn and three frames agree, so one misread frame can't fill in a wrong card.

## ✨ What makes it stand out

The scanning approach isn't new: Stripe's iOS scanner also pairs a card digit
model with the platform's text reader and waits for frames to agree. What's
different is where CardLens runs, who controls the screen, and what it takes
to use it. The [comparison table](#-comparison-and-trade-offs) has the
side-by-side.

### 1. 📱 One API, both platforms

Stripe's scanner is iOS-only (its Android version was removed) and isn't in
Stripe's React Native SDK; Google's card recognition is Android-only, through
a native intent. Using both means two native scanners with two behaviours.
CardLens is one `CardlensView` and one `useCardScanner()`, with every decision
in shared TypeScript, so iOS and Android accept the same cards, need the same
votes and stop at the same moment. Android gets the full design, not a lesser
one:

- **The same pair of readers:** the card digit model on LiteRT, next to ML
  Kit's text recognizer.
- **Close-focus zoom:** many Android phones can't focus as close as a card
  held to fill the screen, so the view zooms in (up to 3×) and the card is
  held further away, where autofocus locks.
- **Android 15 ready:** LiteRT 1.4 ships the 16 KB-aligned native libraries
  that Android 15 devices with 16 KB memory pages require.

### 2. 🎨 Your UI, not a vendor's sheet

Stripe and Google each show their own full-screen sheet: you get the result,
but not the layout, copy, language, right-to-left support, animation or what
happens in between. CardLens is a view: put it anywhere, at any size. Its
bounds are the viewfinder (only text inside them is read), and you draw
anything over it. `useCardScanner()` reports how the scan is going:

| `phase`     | Means                                    | Example hint                        |
| ----------- | ---------------------------------------- | ----------------------------------- |
| `searching` | Nothing card-like in view                | "Point the camera at your card"     |
| `analysing` | Card text in view, no valid number yet   | "Card found, analysing the details" |
| `reading`   | A number has been read; collecting votes | "Hold still, reading your card"     |

Then `card` arrives, and the next screen is yours. The
[example app](apps/example) uses these for corner brackets that change colour,
a sweeping line, the read card over the camera, and a result screen.

### 3. 🔓 Nothing to apply for

Google's card recognition is part of the Google Pay API: production access
needs Google's approval, and devices need Play services. Commercial SDKs need a
licence key and a contract. CardLens is `npm install` and a rebuild: no
approval, account, API key or Play services (the text recognizer is ML Kit's
bundled model, which works offline and without Google services).

### 4. 🪪 Number, expiry and name

Google's result has the number and expiry but not the cardholder's name.
CardLens reads all three, as Stripe's does, and returns what settled: the
number always, the expiry and name when enough frames agreed on them.

### 5. 🏗️ Built on a proven design

It follows Bouncer's CardScan, later Stripe's scanner (see
[Credits](#-credits)): a card-trained model next to the text recognizer, and
votes across frames ([How it works](#-how-it-works)). Most React Native OCR
packages lack both: they run only a general text recognizer, on single frames.

### 6. 🧱 Numbers built from groups (experimental)

An addition we haven't found in other open-source scanners (we haven't
confirmed Stripe's lacks it). A text recognizer rarely reads all 16 embossed
digits in one frame; a different group is usually clipped or blurred. So each
4-4-4-4 number is also split into groups that vote at their position, and when
no frame has read the whole number, the best-voted group at each position is
joined:

```text
            pos 1  pos 2  pos 3  pos 4
frame 1     4263   5582   0283   3815 ✗   read "4263 5582 0283815": merged, one digit dropped
frame 2     4263   5582    —     8315     read "4263 5582 028 8315": third group broken
frame 3     4263    —     0283   8315     read "4263 558 02838315"
            ────   ────   ────   ────
joined      4263   5582   0283   8315     ✓ Luhn  ✓ Visa prefix
```

No frame read all sixteen digits, and the bad group (`3815`) is outvoted. A
joined number must pass Luhn **and** match a card scheme's prefix, and still
needs 3 votes; run through the real core, these three lines, repeated, settle
the number by the sixth frame. It's experimental because the speed-up on real
scans hasn't been measured, and it only handles 4-4-4-4 numbers: Amex and
19-digit numbers still need one frame that reads them whole.

### 7. 🧪 A testable core

All card logic is plain TypeScript with no React Native, camera or device,
covered by 128 unit tests that run in Node. Stripe's logic is Swift inside its
iOS SDK, and Google's is closed. So a misread card can become a unit test: the
lines a frame read in, the expected card out.

### Where Stripe and Google are ahead

- **Accuracy.** Stripe's scanner has years of production tuning, and Google's
  model is Google's. CardLens hasn't been benchmarked yet.
- **Maturity.** Both ship in production. CardLens scans real cards on an
  iPhone, but hasn't been confirmed on an Android phone yet.
- **Scope.** Stripe also offers card image verification for fraud checks.

## 📊 Comparison and trade-offs

### 🆚 How it compares

By feature; accuracy and speed haven't been benchmarked yet.

|                           | **CardLens**             | Stripe CardScan      | Google Pay card recognition           | BlinkCard / Scanbot  | RN OCR packages¹ |
| ------------------------- | ------------------------ | -------------------- | ------------------------------------- | -------------------- | ---------------- |
| iOS                       | ✅                       | ✅                   | ❌                                    | ✅                   | ✅               |
| Android                   | ✅                       | ❌ removed           | ✅                                    | ✅                   | ✅               |
| React Native / Expo       | ✅ one API               | ❌ native iOS SDK    | ❌ native Android intent              | ✅                   | ✅               |
| Camera UI                 | ✅ a view in your screen | ❌ fixed sheet       | ❌ system sheet                       | Limited              | ✅               |
| Card-trained number model | ✅                       | ✅                   | ✅ Google's own                       | ✅                   | ❌               |
| Fields returned           | Number, expiry, name     | Number, expiry, name | Number, expiry (no name)              | Number, expiry, name | You parse them   |
| Votes across frames       | ✅                       | ✅                   | ✅                                    | ✅                   | ❌               |
| Fully on device           | ✅                       | ✅                   | ✅                                    | ✅                   | ✅               |
| Cost and access           | Free, MIT                | Free, MIT            | Google Pay approval and Play services | Paid licence         | Free             |
| Measured accuracy         | ❌ not yet               | Years in production  | Google's                              | —                    | —                |

¹ For example `@react-native-ml-kit/text-recognition`,
`react-native-vision-camera-ocr-plus` and `expo-text-extractor`. These read
text in general; none of them reads a card.

### ⚖️ Trade-offs

| You get                             | You pay                                                                                                   |
| ----------------------------------- | --------------------------------------------------------------------------------------------------------- |
| A card-trained model for the number | 1.7 MB for the model, plus LiteRT and ML Kit's bundled text model on Android (iOS uses Core ML, built in) |
| Votes across frames                 | At least 3 frames per number: a fraction of a second slower than taking the first read                    |
| A view you build your UI around     | You write the screen, the hints and the permission request                                                |
| An Expo module                      | It needs a development build, and bare apps need `install-expo-modules` once                              |
| No vendor                           | No vendor support or accuracy guarantee, and accuracy isn't measured yet                                  |

### ⚠️ Limits

- Latin script only.
- Number groups assume a 4-4-4-4 layout, so Amex and 19-digit numbers need a
  frame that reads them whole.
- No CVV, by design.
- mada cards aren't recognised by their prefix, but their numbers still read.

## 🧩 API

### `<CardlensView />`

| Prop            | Type                                                | Default | What it does                                                              |
| --------------- | --------------------------------------------------- | ------- | ------------------------------------------------------------------------- |
| `active`        | `boolean`                                           | `true`  | `false` keeps the preview showing but stops reading frames                |
| `torch`         | `boolean`                                           | `false` | Turns on the camera light                                                 |
| `detectsDigits` | `boolean`                                           | `true`  | Also runs the card digit model, which reads raised numbers                |
| `onFrameRead`   | `(e: NativeSyntheticEvent<FrameReadEvent>) => void` |         | Receives `{ lines, digits }` for every frame; `useCardScanner` handles it |

The view also takes every `ViewProps`. It stops the camera on its own while
another screen covers it.

### `useCardScanner(options?)`

| Option      | Type                          | What it does                                             |
| ----------- | ----------------------------- | -------------------------------------------------------- |
| `onScanned` | `(card: ScannedCard) => void` | Called once per scan, with the settled card              |
| `paused`    | `boolean`                     | Stops reading, for example while a sheet covers the view |

It returns `{ phase, card, reset, scannerProps }`. Spread `scannerProps` onto
`CardlensView`.

The package also exports `formatCardNumber`, `isLuhnValid`, and the types
`ScannedCard`, `CardScanPhase`, `CardlensViewProps`, `FrameReadEvent` and
`DetectedDigit`.

## 🙏 Credits

The approach isn't new. Bouncer's CardScan
([cardscan-ios](https://github.com/getbouncer/cardscan-ios) and
[cardscan-android](https://github.com/getbouncer/cardscan-android), MIT),
continued as Stripe's
[StripeCardScan](https://github.com/stripe/stripe-ios/tree/master/StripeCardScan)
on iOS, first paired a card-trained model with the platform's text reader and
required several frames to agree. This package follows that design.

The card digit model, `models/ssd_ocr.tflite`, is Stripe's SSD-OCR model,
used under its MIT licence
([`models/LICENSE`](packages/cardlens/models/LICENSE)).

What this package adds:

- the same pairing on Android;
- building a number from groups read in different frames;
- React Native and Expo packaging, with an embeddable view and a standalone
  TypeScript core.

<!-- repo-only:start -->

## 🛠️ Contributing

This section is for working on CardLens itself. It isn't published to npm:
the package's own README, generated from this one, links back here instead.

### 🧰 Prerequisites

| Tool                  | Version                     | For                                       |
| --------------------- | --------------------------- | ----------------------------------------- |
| Node                  | 24 (`.nvmrc`)               | Everything                                |
| Yarn                  | 1.22.22 (Corepack)          | Workspaces                                |
| Xcode and CocoaPods   | Xcode 16 or later (Swift 6) | Building the example on iOS               |
| Android Studio        | JDK 17+, Android SDK 37     | Building the example on Android           |
| A phone with a camera | iOS 16.4+ or Android 7.0+   | Scanning: the iOS simulator has no camera |

### 🗂️ Repository layout

```text
.
├── packages/
│   ├── core/                     cardlens-core: every decision, pure TypeScript
│   │   └── src/
│   │       ├── card.ts           card number helpers: digits, format, brand, Luhn
│   │       ├── digits.ts         the digit model's boxes → a number
│   │       └── scan.ts           one frame's read, votes across frames, phases, stopping
│   └── cardlens/                 the published package: an Expo module
│       ├── src/                  CardlensView, useCardScanner, types
│       ├── ios/                  Swift: camera, crop, Vision, the digit model
│       ├── android/              Kotlin: CameraX, crop, zoom, ML Kit, the digit model
│       ├── models/               ssd_ocr.tflite, shared by both platforms, and its licence
│       └── Cardlens.podspec
├── apps/example/                 an Expo app (SDK 58, dev client) that scans a card
├── .husky/pre-commit            the checks every commit runs
├── docs/
│   ├── how-it-works.md           the scanner end to end
│   └── assets/                   the README's media, loaded from GitHub
│       ├── logo/                 the logo for light and dark themes, as SVG and PNG
│       └── demo.gif, demo.mp4    the example app scanning a test card
└── scripts/
    ├── readme.mjs                generates the package README from this one
    ├── bundle-core.mjs           copies cardlens-core into the package's build
    └── release.mjs               builds, publishes, tags and pushes a release
```

### 🚀 Getting started

```bash
corepack enable
yarn install
yarn build
yarn test
```

To run the example on a phone connected by cable:

```bash
yarn example:ios       # expo run:ios: builds the dev client and installs it
yarn example:android   # expo run:android
yarn example           # Metro only, once the dev client is installed
```

The example needs a development build, because Expo Go can't load native
code. A change to Swift, Kotlin, the podspec or `build.gradle` needs a
rebuild; a change to TypeScript only needs Metro to reload.

The example's Metro config runs `@tap-payments/cardlens` from its `src/`, so
a change there reloads like a change to the app. `cardlens-core` comes from
its `dist/`, so run `yarn build` after changing it. To run the example the
way an app that installed the package from npm does, from `build/`, start
Metro with `CARDLENS_FROM_BUILD=1 yarn example`.

### ⌨️ Commands

Run from the repository root. Turborepo runs each task in every workspace that
has it, and caches the result.

| Command             | What it does                                                               |
| ------------------- | -------------------------------------------------------------------------- |
| `yarn build`        | Builds `cardlens-core`, then `@tap-payments/cardlens` with core bundled in |
| `yarn typecheck`    | `tsc` in every workspace                                                   |
| `yarn lint`         | oxlint, with no warnings allowed                                           |
| `yarn test`         | vitest in `cardlens-core`                                                  |
| `yarn format`       | oxfmt, writing changes                                                     |
| `yarn format:check` | oxfmt, failing on unformatted files                                        |
| `yarn readme`       | Regenerates the package README from this one                               |
| `yarn readme:check` | Fails if the package README is out of date                                 |
| `yarn release`      | Publishes to npm, then tags and pushes (the tag is CardlensKit's release)  |

### 🧭 Where a change goes

| You're changing…                              | Edit                                     | Prove it with                      |
| --------------------------------------------- | ---------------------------------------- | ---------------------------------- |
| What counts as a number, an expiry or a name  | `packages/core/src/scan.ts`              | A test in `scan.test.ts`           |
| How votes add up, or when a scan stops        | `packages/core/src/scan.ts`              | A test in `scan.test.ts`           |
| Turning the model's digit boxes into a number | `packages/core/src/digits.ts`            | A test in `digits.test.ts`         |
| Luhn, formatting or brand detection           | `packages/core/src/card.ts`              | A test in `card.test.ts`           |
| The camera, cropping, focus or the readers    | `ios/*.swift` and `android/**/*.kt`      | The example app, on both platforms |
| The hook or the view's props                  | `packages/cardlens/src/`                 | Typecheck, and the example app     |
| The digit model                               | `models/`, and both `CardDigitDetector`s | The example app, on both platforms |

### 📐 Rules of the codebase

- **Native code captures; TypeScript decides.** Swift and Kotlin only capture
  frames, crop them and run the two readers, then send `{ lines, digits }`.
  Anything that decides what the frame means goes in `cardlens-core`, so both
  platforms behave the same and the decision can be tested.
- **Every change to `cardlens-core` comes with a test**, beside the file it
  changes. When a real card misreads, turn the lines it produced into a test
  case first, then fix it.
- **Keep the platforms in step.** A change to one platform's camera or readers
  needs the same change on the other, or a comment saying why not.
- **Card data stays on the device.** No network calls, and nothing that logs a
  card number, expiry or name outside debug builds.
- **Style:** TypeScript strict, oxfmt (single quotes, 100 columns) and oxlint
  with no warnings. Run `yarn format` before committing.

### 📝 Editing the READMEs

This file is the source. `packages/cardlens/README.md`, which npm
shows, is generated from it by `yarn readme`:

- the part of this file marked `repo-only` (this section) is replaced by a
  short link back to the repository;
- links to files in the repository become GitHub links, so they work on npm;
- npm doesn't render Mermaid, so a diagram sits between `github-only`
  markers, followed by an `npm-only` HTML comment with a plain-text version
  (see How it works). GitHub shows the diagram, npm the text. A Mermaid block
  outside the markers fails `yarn readme`.

Edit this file, run `yarn readme`, and commit both. `yarn readme:check` fails
when you forget.

### ✅ Before opening a pull request

```bash
yarn format:check && yarn lint && yarn typecheck && yarn test && yarn readme:check
```

A [Husky](https://typicode.github.io/husky/) pre-commit hook
(`.husky/pre-commit`) runs these same checks on every commit. `yarn install`
sets it up. Turborepo caches typecheck and test, so a commit re-runs only what
changed. `git commit --no-verify` skips it once.

- Keep a pull request to one change, and say in its description what it fixes
  and how you checked it.
- For native changes, say which phones you scanned real cards on. Attach a
  screenshot or a short recording if the camera's behaviour changed.
- Never commit a real card number. Use test numbers such as
  `4242 4242 4242 4242` or `4263 5582 0283 8315`.

### 🚢 Releasing

Only `@tap-payments/cardlens` is published. `cardlens-core` stays a private
workspace: the package's build copies core's compiled output into
`build/core` and points its imports there (`scripts/bundle-core.mjs`), so an
install from npm needs nothing else.

`yarn release` does the whole release (`scripts/release.mjs`):

```bash
yarn release patch --dry-run   # try it first: everything except publish, commit and push
yarn release patch             # 0.2.0 → 0.2.1; or minor, major, or an exact 1.2.3
```

It stops at the first failure, in this order:

1. **Preflight:** on `main` with nothing uncommitted, level with `origin/main`,
   signed in to npm (`npm login`), and the version and its tag not yet
   taken. A dry run only warns about these.
2. **Checks:** format, lint, typecheck, test and the README check, then
   CardlensKit's Swift tests on an iOS simulator.
3. **Version:** sets it in `package.json` (the podspec reads it from there)
   and in `android/build.gradle`, where `versionCode` goes up by one, and
   copies the root `LICENSE` into the package.
4. **Tarball:** builds the package and checks the file list: the required
   files are there, no source maps or tests, and nothing in `build` imports
   `cardlens-core`.
5. **Podspec:** `pod lib lint CardlensKit.podspec`, so a podspec CocoaPods
   couldn't install from the tag stops the release before anything is
   published.
6. **Publish:** `npm publish`, under `latest`, or `next` for a prerelease such
   as `1.0.0-beta.0`. npm asks for a one-time password here if your account
   uses two-factor authentication.
7. **Record:** commits `Package: <version>`, tags `v<version>` and pushes
   both. That tag is CardlensKit's release: Swift Package Manager installs
   from it. Nothing goes to the CocoaPods trunk, which is read-only.

A failure before step 6 undoes the version change. If the commit or push
fails after publishing, the script prints the git commands left to run.

<!-- repo-only:end -->

## 📄 License

MIT. The bundled card digit model is MIT-licensed by Stripe.
