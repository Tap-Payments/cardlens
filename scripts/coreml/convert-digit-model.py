"""Builds scripts/coreml/SSDOcr.mlpackage, the Core ML copy of models/ssd_ocr.tflite,
and compiles it into CardlensKit (ios/CardlensKit/Resources/SSDOcr.mlmodelc),
which is what apps ship and load.

iOS runs the card digit model with Core ML, which ships with the OS, so
CardlensKit needs no TensorFlow Lite library (and Swift Package Manager has no
official one). Android keeps running the .tflite file. Both come from the same
trained weights: this script converts one into the other, then proves they
still agree before it writes anything.

    uv venv -p 3.12 .venv && source .venv/bin/activate
    uv pip install -r scripts/coreml/requirements.txt
    python scripts/coreml/convert-digit-model.py

Path: .tflite -> ONNX (tf2onnx) -> PyTorch (onnx2torch) -> Core ML
(coremltools). coremltools cannot read a .tflite file, and has not read ONNX
since version 6, hence the two hops.

The model keeps the .tflite contract exactly (models/README.md): the same
float input, already normalised, and the same two raw outputs, now named
`scores` and `boxes`. So the Swift decoding is unchanged from the TensorFlow
Lite version, and stays line for line with Android's.

Weights and maths are 16-bit (FLOAT16). That halves the file, lets Core ML run
the model on the Neural Engine (about five times faster than 32-bit on an M-series
Mac), and still finds exactly the same digit boxes as the original on every
check below. The check fails the build otherwise.

The checks draw test cards (flat and raised digits, tilted, blurred, noisy)
rather than use photos, so no real card ever enters the repository.
"""

import math
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
import onnx
import tensorflow as tf
import tf2onnx
import torch
import coremltools as ct
from onnx2torch import convert as onnx_to_torch
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[2]
MODELS = ROOT / "packages/cardlens/models"
SOURCE = MODELS / "ssd_ocr.tflite"
# Kept here, not in models/: Android ships that folder whole as its assets.
TARGET = Path(__file__).resolve().parent / "SSDOcr.mlpackage"
# Compiled ahead of time so every installer ships the same thing: Swift
# Package Manager and CocoaPods copy it as it is, and nothing compiles a model
# on the user's phone.
COMPILED_INTO = ROOT / "packages/cardlens/ios/CardlensKit/Resources"

WIDTH, HEIGHT = 600, 375
CLASS_COUNT, COORDINATES, PER_CELL = 11, 4, 3
FEATURE_MAPS = [(38, 24), (19, 12)]
MIN_CONFIDENCE = 0.5


def convert() -> ct.models.MLModel:
    with tempfile.TemporaryDirectory() as tmp:
        onnx_path = Path(tmp) / "ssd_ocr.onnx"
        tf2onnx.convert.from_tflite(str(SOURCE), opset=17, output_path=str(onnx_path))
        module = onnx_to_torch(onnx.load(str(onnx_path))).eval()
    example = torch.zeros(1, HEIGHT, WIDTH, 3)
    traced = torch.jit.trace(module, example)
    model = ct.convert(
        traced,
        inputs=[ct.TensorType(name="input_0", shape=(1, HEIGHT, WIDTH, 3))],
        outputs=[ct.TensorType(name="scores"), ct.TensorType(name="boxes")],
        convert_to="mlprogram",
        compute_precision=ct.precision.FLOAT16,
        minimum_deployment_target=ct.target.iOS15,
    )
    model.short_description = (
        "Card number digit detector (Stripe SSD-OCR 1.1.1.16, MIT), converted from "
        "ssd_ocr.tflite by scripts/coreml/convert-digit-model.py."
    )
    model.input_description["input_0"] = "RGB card image 600x375, each channel (value - 127.5) / 128.5"
    model.output_description["scores"] = "11 class scores per prior: background, digits 1-9, then 0"
    model.output_description["boxes"] = "4 box offsets per prior"
    return model


# Decoding: the same as ios/CardDigitDetector.swift and Android's CardDigitDetector.kt.


def make_priors() -> np.ndarray:
    ratio, priors = math.sqrt(3), []
    for (map_w, map_h), shrinkage, min_size, max_size in [((38, 24), 16, 14, 30), ((19, 12), 31, 30, 45)]:
        scale_w, scale_h = WIDTH / shrinkage, HEIGHT / shrinkage
        for i in range(map_w * map_h * PER_CELL):
            row, column = i // PER_CELL // map_w, (i // PER_CELL) % map_w
            size, aspect = [(min_size, 1), (math.sqrt(max_size * min_size), ratio), (min_size, ratio)][i % PER_CELL]
            clamp = lambda v: min(max(v, 0), 1)
            priors.append((clamp((column + 0.5) / scale_w), clamp((row + 0.5) / scale_h),
                           clamp(size / WIDTH), clamp(size / HEIGHT * aspect)))
    return np.array(priors, dtype=np.float32)


PRIORS = make_priors()


def rearrange(values: np.ndarray, per_prior: int) -> np.ndarray:
    out, offset = np.zeros_like(values), 0
    for map_w, map_h in FEATURE_MAPS:
        count = map_w * map_h * PER_CELL * per_prior
        per_row = count // map_h
        block = values[offset:offset + count].reshape(per_row, map_h)
        out[offset:offset + count] = block.T.reshape(-1)
        offset += count
    return out


def decode(scores: np.ndarray, boxes: np.ndarray) -> list:
    s = rearrange(scores, CLASS_COUNT).reshape(-1, CLASS_COUNT)
    b = rearrange(boxes, COORDINATES).reshape(-1, COORDINATES)
    e = np.exp(s)
    probabilities = e / e.sum(axis=1, keepdims=True)
    found = []
    for prior, c in zip(*np.nonzero(probabilities[:, 1:] >= MIN_CONFIDENCE)):
        c += 1
        px, py, pw, ph = PRIORS[prior]
        cx, cy = b[prior, 0] * 0.1 * pw + px, b[prior, 1] * 0.1 * ph + py
        w, h = math.exp(b[prior, 2] * 0.2) * pw, math.exp(b[prior, 3] * 0.2) * ph
        found.append((0 if c == 10 else int(c), cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2))
    return found


def overlap(a, b) -> float:
    ix = max(0.0, min(a[3], b[3]) - max(a[1], b[1]))
    iy = max(0.0, min(a[4], b[4]) - max(a[2], b[2]))
    inter = ix * iy
    union = (a[3] - a[1]) * (a[4] - a[2]) + (b[3] - b[1]) * (b[4] - b[2]) - inter
    return inter / union if union > 0 else 0.0


# Test cards.


def draw_card(number, background, ink, raised=False, angle=0.0, noise=0.0, blur=0.0,
              font="Courier New Bold.ttf", size=46):
    fonts = Path("/System/Library/Fonts/Supplemental")
    image = Image.new("RGB", (WIDTH, HEIGHT), background)
    pen = ImageDraw.Draw(image)
    big = ImageFont.truetype(str(fonts / font), size)
    small = ImageFont.truetype(str(fonts / "Courier New Bold.ttf"), 26)
    if raised:
        pen.text((62, 192), number, font=big, fill=tuple(max(0, v - 70) for v in background))
        pen.text((59, 189), number, font=big, fill=tuple(min(255, v + 60) for v in background))
    pen.text((60, 190), number, font=big, fill=ink)
    pen.text((60, 270), "12/29", font=small, fill=ink)
    pen.text((60, 310), "CARD HOLDER", font=small, fill=ink)
    if angle:
        image = image.rotate(angle, fillcolor=background)
    if blur:
        image = image.filter(ImageFilter.GaussianBlur(blur))
    pixels = np.asarray(image).astype(np.float32)
    if noise:
        pixels = np.clip(pixels + np.random.default_rng(1).normal(0, noise, pixels.shape), 0, 255)
    return pixels


CARDS = {
    "flat, light digits": draw_card("4242 4242 4242 4242", (30, 40, 70), (240, 240, 240)),
    "flat, dark digits": draw_card("5555 5555 5555 4444", (225, 225, 215), (30, 30, 30)),
    "raised, silver": draw_card("4000 0566 5566 5556", (150, 150, 155), (200, 200, 205), raised=True),
    "raised, gold, tilted": draw_card("3782 822463 10005", (190, 150, 70), (235, 215, 160), raised=True, angle=3),
    "blurred and noisy": draw_card("6011 1111 1111 1117", (60, 60, 60), (230, 230, 230), noise=18, blur=1.2),
    "another typeface": draw_card("4242 4242 4242 4242", (20, 20, 20), (220, 220, 220), font="Andale Mono.ttf", size=42),
    "random noise": np.random.default_rng(7).uniform(0, 255, (HEIGHT, WIDTH, 3)).astype(np.float32),
    "plain grey": np.full((HEIGHT, WIDTH, 3), 128, np.float32),
}


def check(model: ct.models.MLModel) -> bool:
    interpreter = tf.lite.Interpreter(model_path=str(SOURCE))
    interpreter.allocate_tensors()
    input_index = interpreter.get_input_details()[0]["index"]
    output_indexes = [d["index"] for d in interpreter.get_output_details()]
    agree = True
    print(f"{'test card':22} {'tflite boxes':>12} {'core ml boxes':>14}  result")
    for name, pixels in CARDS.items():
        x = ((pixels - 127.5) / 128.5)[None].astype(np.float32)
        interpreter.set_tensor(input_index, x)
        interpreter.invoke()
        first, second = (interpreter.get_tensor(i)[0] for i in output_indexes)
        scores, boxes = (first, second) if first.size == len(PRIORS) * CLASS_COUNT else (second, first)
        expected = decode(scores, boxes)
        out = model.predict({"input_0": x})
        got = decode(out["scores"][0], out["boxes"][0])
        matched = sum(any(g[0] == e[0] and overlap(g, e) > 0.9 for g in got) for e in expected)
        same = matched == len(expected) == len(got)
        agree &= same
        print(f"{name:22} {len(expected):12} {len(got):14}  {'same' if same else 'DIFFERENT'}")
    return agree


def main() -> int:
    model = convert()
    if not check(model):
        print("Core ML and TensorFlow Lite disagree: SSDOcr.mlpackage left unchanged.")
        return 1
    if TARGET.exists():
        shutil.rmtree(TARGET)
    model.save(str(TARGET))
    print(f"Wrote {TARGET.relative_to(ROOT)}")
    compiled = COMPILED_INTO / "SSDOcr.mlmodelc"
    if compiled.exists():
        shutil.rmtree(compiled)
    subprocess.run(["xcrun", "coremlcompiler", "compile", str(TARGET), str(COMPILED_INTO)],
                   check=True, stdout=subprocess.DEVNULL)
    print(f"Wrote {compiled.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
