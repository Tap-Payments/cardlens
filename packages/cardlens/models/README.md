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

# SSDOcr (Core ML)

The same model for Core ML, which iOS runs with no extra library. Android keeps
running `ssd_ocr.tflite`.

- **Made by** `scripts/coreml/convert-digit-model.py` (versions pinned in
  `scripts/coreml/requirements.txt`), from `ssd_ocr.tflite` through ONNX and
  PyTorch. Do not edit it by hand: rerun the script.
- **Same contract** as above. The input is `input_0`, and the outputs are named
  `scores` (Output A) and `boxes` (Output B) instead of being told apart by size.
- **16-bit** weights and maths: 1.7 MB, and it can run on the Neural Engine.
- **What apps ship** is the compiled copy the script also writes,
  `ios/CardlensKit/Resources/SSDOcr.mlmodelc`. Its source, `SSDOcr.mlpackage`,
  sits beside the script in `scripts/coreml/`, kept in git so the model can be
  opened in Xcode. It is not in this folder because Android ships this folder
  whole as its assets.
- **Checked on every build:** the script draws test cards (flat and raised digits,
  tilted, blurred, noisy), runs both models, and writes nothing unless the Core ML
  one finds exactly the same digit boxes as the original.
