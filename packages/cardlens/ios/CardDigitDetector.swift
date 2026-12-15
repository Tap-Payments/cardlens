// Finds the digits of a card number in a camera frame, with a model trained
// on payment cards (models/ssd_ocr.tflite — Stripe's SSD-OCR, MIT; see
// models/README.md for its contract).
//
// This half only does the tensor work: cut the card out of the frame, size it
// to what the model was trained on, run it, and turn its raw outputs into
// candidate digit boxes. Which candidates make a card number — overlap
// suppression, layout, Luhn — is decided in TypeScript (`cardlens-core`,
// digits.ts), where it is tested. Android's CardDigitDetector.kt
// is the same decoding, line for line.
//
// Not thread-safe: one instance, used only on the scanner's video queue.

import CoreImage
import CoreVideo
import Foundation
import TensorFlowLite

final class CardDigitDetector {
  /// What the model was trained on: a card, 600 × 375.
  static let inputWidth = 600
  static let inputHeight = 375

  private static let imageMean: Float = 127.5
  private static let imageStd: Float = 128.5
  /// Background, then digits 1–9, then 0.
  private static let classCount = 11
  private static let coordinateCount = 4
  private static let priorsPerCell = 3
  /// Below this a class is not worth sending: Stripe's own threshold.
  private static let minimumConfidence: Float = 0.5
  private static let centerVariance: Float = 0.1
  private static let sizeVariance: Float = 0.2
  /// The two feature maps the model predicts from, as (width, height).
  private static let featureMaps = [(width: 38, height: 24), (width: 19, height: 12)]
  private static let priors = makePriors()

  private let interpreter: Interpreter
  private let context = CIContext(options: [.useSoftwareRenderer: false])
  private var rgba = [UInt8](repeating: 0, count: inputWidth * inputHeight * 4)
  private var input = [Float](repeating: 0, count: inputWidth * inputHeight * 3)

  /// Nil when the model is missing from the app or the runtime refuses it.
  init?() {
    guard
      let bundleURL = Bundle(for: CardDigitDetector.self)
        .url(forResource: "CardlensModels", withExtension: "bundle"),
      let modelPath = Bundle(url: bundleURL)?.path(forResource: "ssd_ocr", ofType: "tflite")
    else {
      NSLog("[Cardlens] Card digit model not found in the app")
      return nil
    }
    do {
      var options = Interpreter.Options()
      options.threadCount = 2
      interpreter = try Interpreter(modelPath: modelPath, options: options)
      try interpreter.allocateTensors()
    } catch {
      NSLog("[Cardlens] Card digit model failed to load: \(error)")
      return nil
    }
  }

  /// One digit the model is fairly sure of. Coordinates are 0–1 of the card image.
  struct Candidate {
    let digit: Int
    let confidence: Float
    let left: Float
    let top: Float
    let right: Float
    let bottom: Float

    var dictionary: [String: Any] {
      [
        "digit": digit, "confidence": confidence,
        "left": left, "top": top, "right": right, "bottom": bottom,
      ]
    }
  }

  /// Candidates for the part of `pixelBuffer` inside `region` (normalised,
  /// top-left origin, upright). Empty when the model finds nothing or fails.
  func detect(in pixelBuffer: CVPixelBuffer, region: CGRect) -> [Candidate] {
    guard fillInput(from: pixelBuffer, region: region) else { return [] }
    do {
      let data = input.withUnsafeBufferPointer { Data(buffer: $0) }
      try interpreter.copy(data, toInputAt: 0)
      try interpreter.invoke()

      let first = try floats(interpreter.output(at: 0))
      let second = try floats(interpreter.output(at: 1))
      let priorCount = Self.priors.count
      // Told apart by size: the class scores are 11 per prior, the boxes 4.
      let (scores, boxes) = first.count == priorCount * Self.classCount ? (first, second) : (second, first)
      guard scores.count == priorCount * Self.classCount, boxes.count == priorCount * Self.coordinateCount
      else {
        NSLog("[Cardlens] Card digit model outputs have unexpected sizes")
        return []
      }
      return Self.decode(scores: scores, boxes: boxes)
    } catch {
      NSLog("[Cardlens] Card digit model failed on a frame: \(error)")
      return []
    }
  }

  // MARK: - Input

  /// The region, stretched to 600 × 375, as normalised RGB floats in `input`.
  private func fillInput(from pixelBuffer: CVPixelBuffer, region: CGRect) -> Bool {
    let image = CIImage(cvPixelBuffer: pixelBuffer)
    let extent = image.extent
    // CIImage's origin is bottom-left; the region's is top-left.
    let crop = CGRect(
      x: extent.minX + region.minX * extent.width,
      y: extent.minY + (1 - region.maxY) * extent.height,
      width: region.width * extent.width,
      height: region.height * extent.height
    )
    guard crop.width > 0, crop.height > 0 else { return false }

    let scaled = image
      .cropped(to: crop)
      .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
      .transformed(by: CGAffineTransform(
        scaleX: CGFloat(Self.inputWidth) / crop.width,
        y: CGFloat(Self.inputHeight) / crop.height
      ))

    // Through a CGImage into a CGContext, whose memory is top row first —
    // the order the model reads. (CIContext's own toBitmap leaves the row
    // order to the renderer.)
    let bounds = CGRect(x: 0, y: 0, width: Self.inputWidth, height: Self.inputHeight)
    guard let cgImage = context.createCGImage(scaled, from: bounds) else { return false }
    let drawn = rgba.withUnsafeMutableBytes { buffer -> Bool in
      guard let bitmap = CGContext(
        data: buffer.baseAddress,
        width: Self.inputWidth,
        height: Self.inputHeight,
        bitsPerComponent: 8,
        bytesPerRow: Self.inputWidth * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
      ) else { return false }
      bitmap.draw(cgImage, in: bounds)
      return true
    }
    guard drawn else { return false }

    let pixels = Self.inputWidth * Self.inputHeight
    for i in 0..<pixels {
      input[i * 3] = (Float(rgba[i * 4]) - Self.imageMean) / Self.imageStd
      input[i * 3 + 1] = (Float(rgba[i * 4 + 1]) - Self.imageMean) / Self.imageStd
      input[i * 3 + 2] = (Float(rgba[i * 4 + 2]) - Self.imageMean) / Self.imageStd
    }
    return true
  }

  private func floats(_ tensor: Tensor) -> [Float] {
    tensor.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
  }

  // MARK: - Decoding

  /// Raw outputs → every (prior, digit) the model gives at least
  /// minimumConfidence, with its box. Mirrors Stripe's SSDOcr.kt up to, not
  /// including, non-maximum suppression.
  private static func decode(scores rawScores: [Float], boxes rawBoxes: [Float]) -> [Candidate] {
    let scores = rearrange(rawScores, valuesPerPrior: classCount)
    let boxes = rearrange(rawBoxes, valuesPerPrior: coordinateCount)
    var candidates: [Candidate] = []

    for prior in 0..<priors.count {
      let base = prior * classCount
      // Softmax over this prior's classes.
      var sum: Float = 0
      var probabilities = [Float](repeating: 0, count: classCount)
      for c in 0..<classCount {
        probabilities[c] = exp(scores[base + c])
        sum += probabilities[c]
      }

      var box: (left: Float, top: Float, right: Float, bottom: Float)?
      for c in 1..<classCount {
        let confidence = probabilities[c] / sum
        guard confidence >= minimumConfidence else { continue }
        if box == nil { box = decodeBox(boxes, prior: prior) }
        guard let box else { continue }
        candidates.append(Candidate(
          digit: c == 10 ? 0 : c,
          confidence: confidence,
          left: box.left, top: box.top, right: box.right, bottom: box.bottom
        ))
      }
    }
    return candidates
  }

  /// The prior's offsets applied to the prior, in corner form.
  private static func decodeBox(_ boxes: [Float], prior: Int) -> (left: Float, top: Float, right: Float, bottom: Float) {
    let p = priors[prior]
    let o = prior * coordinateCount
    let centerX = boxes[o] * centerVariance * p.width + p.centerX
    let centerY = boxes[o + 1] * centerVariance * p.height + p.centerY
    let width = exp(boxes[o + 2] * sizeVariance) * p.width
    let height = exp(boxes[o + 3] * sizeVariance) * p.height
    return (centerX - width / 2, centerY - height / 2, centerX + width / 2, centerY + height / 2)
  }

  /// The model writes each feature map row-fastest; the priors are listed
  /// cell by cell. Within each map, value k of row `step` moves from
  /// `k * height + step` to `step * (count / height) + k`. (Stripe's
  /// rearrangeOCRArray.)
  private static func rearrange(_ values: [Float], valuesPerPrior: Int) -> [Float] {
    var out = [Float](repeating: 0, count: values.count)
    var offset = 0
    for map in featureMaps {
      let count = map.width * map.height * priorsPerCell * valuesPerPrior
      let perRow = count / map.height
      for step in 0..<map.height {
        for k in 0..<perRow {
          out[offset + step * perRow + k] = values[offset + k * map.height + step]
        }
      }
      offset += count
    }
    return out
  }

  // MARK: - Priors

  private struct Prior {
    let centerX: Float
    let centerY: Float
    let width: Float
    let height: Float
  }

  /// The 3,420 SSD priors the model was trained with (Stripe's combinePriors).
  private static func makePriors() -> [Prior] {
    let layers: [(map: (Int, Int), shrinkage: Float, minSize: Float, maxSize: Float)] = [
      ((38, 24), 16, 14, 30),
      ((19, 12), 31, 30, 45),
    ]
    let ratio = Float(3).squareRoot()
    let imageWidth = Float(inputWidth)
    let imageHeight = Float(inputHeight)
    var priors: [Prior] = []

    for layer in layers {
      let (mapWidth, mapHeight) = layer.map
      let scaleWidth = imageWidth / layer.shrinkage
      let scaleHeight = imageHeight / layer.shrinkage
      for index in 0..<(mapWidth * mapHeight * priorsPerCell) {
        let row = index / priorsPerCell / mapWidth
        let column = (index / priorsPerCell) % mapWidth
        let (size, aspect): (Float, Float)
        switch index % priorsPerCell {
        case 0: (size, aspect) = (layer.minSize, 1)
        case 1: (size, aspect) = ((layer.maxSize * layer.minSize).squareRoot(), ratio)
        default: (size, aspect) = (layer.minSize, ratio)
        }
        priors.append(Prior(
          centerX: clamp((Float(column) + 0.5) / scaleWidth),
          centerY: clamp((Float(row) + 0.5) / scaleHeight),
          width: clamp(size / imageWidth),
          height: clamp(size / imageHeight * aspect)
        ))
      }
    }
    return priors
  }

  private static func clamp(_ value: Float) -> Float { min(max(value, 0), 1) }
}
