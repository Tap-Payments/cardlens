# How CardLens works

How CardLens turns a camera pointed at a payment card into a card number, an
expiry and a cardholder name, entirely on the device.

> The [README](../README.md) has its status and checklist.

## The idea

A single camera frame is never trusted. Every frame is read by two readers:

- a **card digit model**, a small neural network trained only on card
  numbers, which is best at the number, raised (embossed) digits included;
- the phone's **text recognizer** (Apple Vision on iOS, ML Kit on Android),
  the only one that can read the expiry and the name.

Each frame's result is one **vote**. A number must pass the Luhn checksum to
vote at all, and a value is accepted only once several frames agree.

```
native:  camera ─► crop to what the user sees ─┬─► text recognizer ─► lines ───┐
                                               └─► digit model ─► digit boxes ─┤
                                                         one event per frame ◄─┘
core:    event ─► one frame's read ─► votes across frames ─► settled card
```

The native code (Swift, Kotlin) only captures frames and runs the two readers.
Every decision lives in `cardlens-core`, in pure TypeScript, so it is the same
on both platforms and is unit-tested without a device.

## 1. The camera

- **Capture:** the back camera at 1080p with continuous autofocus. One frame is
  read at a time, and late frames are dropped.
- **Focus on Android:** many phones cannot focus as close as a card held to
  fill the view. The view computes a zoom (up to 3×) that makes the user hold
  the card further away, where autofocus can lock.
- **Only what the user sees:** the preview fills its view, so the camera sees
  more than the screen shows. Each frame is cropped to the visible part, so
  text around the card is ignored.
- **Text recognizer:** Vision with language correction off, since it
  "corrects" digits and surnames into words. ML Kit's bundled model, which works
  offline and without Google Play services. Lines come back in reading order.
- **Digit model:** Stripe's SSD-OCR (MIT, 1.6 MB), run on Core ML (iOS,
  converted from the same weights) or LiteRT (Android). On by default. The crop is resized to 600×375, and every digit the model is at
  least 50% sure of is returned with its box.
- **Event:** each frame sends `{ lines, digits }`, even when empty, so an empty
  frame signals that the card has left the view.
- **Props:** `active` pauses reading without stopping the preview, and `torch`
  turns on the light. The camera stops while another screen covers the view.

## 2. Reading one frame

**The number from the digit model.** Duplicate boxes for the same digit are
merged, the digits are put in reading order (one row, or a 4×4 block on
"quick read" cards), and the result must be 13–19 digits and pass Luhn.

**The number from the text.** Letters OCR mistakes for digits are mapped back
(`O → 0`, `I → 1`, `B → 8` and so on), but only inside tokens that already
contain a digit. Every run of digit groups, within a line and across lines,
becomes a candidate. Each must pass Luhn, and one that matches a card scheme
(Visa, Mastercard, Amex) beats one that does not.

**The expiry.** `MM/YY` or `MM/20YY`. When a card prints two dates, the later
one is the expiry.

**The name.** An upper-case line of 2–4 words and 4–26 characters, containing
no word from a stop list (VALID, VISA, PLATINUM…). If several lines qualify,
the lowest one wins, since names sit low on a card.

**Number groups.** The text recognizer rarely reads all 16 embossed digits in
one frame, but it reads most groups right in some frame. So each 4-4-4-4
number is also split into its four groups, placed by position wherever the
line makes the position certain.

**Merging.** When the digit model found a number, it replaces the text
reader's number for that frame.

## 3. Agreement across frames

Every frame's read is added to a running count of votes.

| Value             | Votes needed                                            |
| ----------------- | ------------------------------------------------------- |
| Number            | 3 matching frames                                       |
| Expiry, name      | 3 matching frames, more than half of that field's reads |
| Each number group | 2 at its position                                       |

- **Assembled numbers:** when no frame has read the number whole, the
  best-voted group at each position are joined. The joined number counts only
  if it passes Luhn and matches a card scheme, and it still needs its 3 votes.
- **Expiry and name:** nothing checks them the way Luhn checks the number,
  and embossed letters and digits come back a different way in nearly every
  frame, so a value must win most of its field's reads, not just repeat. An
  expiry also counts only between this month and ten years ahead. One that
  never agrees is left out, for the user to type.
- **Stopping:** the scan returns once the number has settled and either the
  expiry and name have too, or about two seconds (8 frames) have passed. A card
  with no readable name does not hold the user, and the result is never
  returned without the number.
- **Phases for the UI:** `searching` (nothing card-like in view), `analysing`
  (card text in view, no valid number yet) and `reading` (a number has been
  read). An empty frame goes back to `searching`, but the votes are kept.

### Example

| Frame | What was read                                                           | After this frame            |
| ----- | ----------------------------------------------------------------------- | --------------------------- |
| 1     | Text: `08/29`                                                           | expiry ×1                   |
| 2     | Text: `4263 5582 0283 831` and `08/29`                                  | expiry ×2, groups 1–3 ×1    |
| 3     | Model: `4263558202838315`. Text: `08/29`                                | number ×1, expiry ×3        |
| 4     | Model: the number. Text: `JANE A DOE`                                   | number ×2, name ×1          |
| 5     | Text: the number and `JANE A DOE` (the model missed this blurred frame) | number ×3, settled, name ×2 |
| 6     | Model: the number. Text: `JANE A DOE`                                   | name ×3, done               |

Result: `4263 5582 0283 8315`, `08/29`, `JANE A DOE`.

## Privacy

Everything runs on the device: no network, no API key, no account. Frames are
discarded after reading, and release builds never log card data.

## Limits

- Latin script only.
- Number groups assume 4-4-4-4, so Amex and 19-digit numbers need one frame
  that reads them whole.
- mada is not recognised by its prefix, though it still reads.
- No CVV.
- No measured accuracy yet.

## Credits

The digit model and its decoding come from Bouncer's CardScan, continued by
Stripe, under the MIT License.
