# ssd_ocr.tflite

A digit detector trained on payment cards: given a card image it finds each
digit of the card number, with its value and where it sits. It reads the
number only; the expiry and the name still come from the text recognizer.

- **Origin**: Bouncer's CardScan, now Stripe's. Copied unchanged from
  `stripe-android` at tag `v21.29.2`,
  `stripecardscan/src/main/assets/darknite_1_1_1_16.tflite` (model 1.1.1.16).
- **SHA-256**: `8d8e3f79aa0783ab0cfa5c8d65d663a9da6ba99401efb2298aaaee387c3b00d6`
  (the hash Stripe's own loader checks).
- **Licence**: MIT, see [LICENSE](LICENSE).

## Contract

|          |                                                                                  |
| -------- | -------------------------------------------------------------------------------- |
| Input    | `float32[1, 375, 600, 3]`: RGB, each channel `(value - 127.5) / 128.5`           |
| Output A | `float32[1, 37620]`: class scores, 11 per prior (background, digits 1–9, then 0) |
| Output B | `float32[1, 13680]`: box offsets, 4 per prior                                    |
| Priors   | 3,420 SSD priors over two feature maps, 38×24 and 19×12, 3 per cell              |

The two outputs are told apart by size, not by index. Decoding, from raw
outputs to candidate digit boxes, is the same on both platforms
(`ios/CardDigitDetector.swift`, `android/.../CardDigitDetector.kt`); what the
boxes mean is decided in TypeScript (`cardlens-core`, `src/digits.ts`).
