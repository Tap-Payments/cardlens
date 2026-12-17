// Finds the digits of a card number in a camera frame, with a model trained
// on payment cards: Stripe's SSD-OCR (MIT), run by Core ML, which ships with
// iOS. The model is SSDOcr.mlmodelc in Resources/, compiled from
// scripts/coreml/SSDOcr.mlpackage, itself converted from the models/ssd_ocr.tflite
// Android runs, and checked to find the same digits
// (scripts/coreml/convert-digit-model.py). See models/README.md for its contract.
//
// This half only does the tensor work: cut the visible part out of the frame,
// size it to what the model was trained on, run it, and turn its raw outputs
// into candidate digit boxes. Which candidates make a card number — overlap
// suppression, layout, Luhn — is CardDigits.swift's. Android's
// CardDigitDetector.kt is the same decoding, line for line.
//
// Not thread-safe: one instance, used only on the camera's video queue.

import CoreImage
import CoreML
import CoreVideo
import Foundation

final class CardDigitModel {
  /// What the model was trained on: a card, 600 × 375.
  static let inputWidth = 600
  static let inputHeight = 375

  private static let imageMean: Float = 127.5
  private static let imageStd: Float = 128.5
  /// Background, then digits 1–9, then 0.
  private static let classCount = 11
  private static let coordinateCount = 4
  private static let priorsPerCell = 3
  /// Below this a class is not worth keeping: Stripe's own threshold.
  private static let minimumConfidence: Float = 0.5
  private static let centerVariance: Float = 0.1
  private static let sizeVariance: Float = 0.2
  /// The two feature maps the model predicts from, as (width, height).
  private static let featureMaps = [(width: 38, height: 24), (width: 19, height: 12)]
  private static let priors = makePriors()

  private static let modelName = "SSDOcr"
  /// The resource bundles CocoaPods builds: CardlensKit.podspec's, and the
  /// React Native module's (Cardlens.podspec).
  private static let podBundles = ["CardlensKit", "CardlensModels"]

  private let model: MLModel
  private let input: MLMultiArray
  private let context = CIContext(options: [.useSoftwareRenderer: false])
  private var rgba = [UInt8](repeating: 0, count: inputWidth * inputHeight * 4)

  /// Nil when the model is missing from the app or Core ML refuses it; the
  /// camera then reads with the text recognizer alone.
  init?() {
    guard let url = Self.modelURL() else {
      NSLog("[Cardlens] Card digit model not found in the app")
      return nil
    }
    do {
      let configuration = MLModelConfiguration()
      // The Neural Engine where there is one: the model is 16-bit for it.
      configuration.computeUnits = .all
      model = try MLModel(contentsOf: url, configuration: configuration)
      input = try MLMultiArray(
        shape: [1, NSNumber(value: Self.inputHeight), NSNumber(value: Self.inputWidth), 3],
        dataType: .float32
      )
    } catch {
      NSLog("[Cardlens] Card digit model failed to load: \(error)")
      return nil
    }
  }

  /// Wherever the installer put it: Swift Package Manager's own bundle, a pod's
  /// resource bundle, or the app itself.
  private static func modelURL() -> URL? {
    #if SWIFT_PACKAGE
    if let url = Bundle.module.url(forResource: modelName, withExtension: "mlmodelc") { return url }
    #endif
    for host in [Bundle(for: CardDigitModel.self), Bundle.main] {
      if let url = host.url(forResource: modelName, withExtension: "mlmodelc") { return url }
      for name in podBundles {
        if let bundle = host.url(forResource: name, withExtension: "bundle").flatMap(Bundle.init(url:)),
           let url = bundle.url(forResource: modelName, withExtension: "mlmodelc") {
          return url
        }
      }
    }
    return nil
  }

  /// Candidates for the part of `pixelBuffer` inside `region` (normalised,
  /// top-left origin, upright). Empty when the model finds nothing or fails.
  func detect(in pixelBuffer: CVPixelBuffer, region: CGRect) -> [DigitBox] {
    guard fillInput(from: pixelBuffer, region: region) else { return [] }
    do {
      let output = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input_0": input]))
      guard let scores = output.featureValue(for: "scores")?.multiArrayValue.map(Self.floats),
            let boxes = output.featureValue(for: "boxes")?.multiArrayValue.map(Self.floats),
            scores.count == Self.priors.count * Self.classCount,
            boxes.count == Self.priors.count * Self.coordinateCount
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

    // Contiguous [1, 375, 600, 3]: made by this class with default strides.
    let floats = input.dataPointer.assumingMemoryBound(to: Float.self)
    let pixels = Self.inputWidth * Self.inputHeight
    for i in 0..<pixels {
      floats[i * 3] = (Float(rgba[i * 4]) - Self.imageMean) / Self.imageStd
      floats[i * 3 + 1] = (Float(rgba[i * 4 + 1]) - Self.imageMean) / Self.imageStd
      floats[i * 3 + 2] = (Float(rgba[i * 4 + 2]) - Self.imageMean) / Self.imageStd
    }
    return true
  }

  /// A model output as plain floats. They come back as float32 [1, n]; any
  /// other type is read value by value rather than misread.
  private static func floats(_ array: MLMultiArray) -> [Float] {
    if array.dataType == .float32 {
      let pointer = array.dataPointer.assumingMemoryBound(to: Float.self)
      return Array(UnsafeBufferPointer(start: pointer, count: array.count))
    }
    return (0..<array.count).map { array[$0].floatValue }
  }

  // MARK: - Decoding

  /// Raw outputs → every (prior, digit) the model gives at least
  /// minimumConfidence, with its box. Mirrors Stripe's SSDOcr.kt up to, not
  /// including, non-maximum suppression (CardDigits.swift does that).
  private static func decode(scores rawScores: [Float], boxes rawBoxes: [Float]) -> [DigitBox] {
    let scores = rearrange(rawScores, valuesPerPrior: classCount)
    let boxes = rearrange(rawBoxes, valuesPerPrior: coordinateCount)
    var candidates: [DigitBox] = []
    var probabilities = [Float](repeating: 0, count: classCount)

    for prior in 0..<priors.count {
      let base = prior * classCount
      // Softmax over this prior's classes.
      var sum: Float = 0
      for c in 0..<classCount {
        probabilities[c] = exp(scores[base + c])
        sum += probabilities[c]
      }

      var box: (left: Float, top: Float, right: Float, bottom: Float)?
      for c in 1..<classCount {
        let confidence = probabilities[c] / sum
        guard confidence >= minimumConfidence else { continue }
        let found = box ?? decodeBox(boxes, prior: prior)
        box = found
        candidates.append(DigitBox(
          digit: c == 10 ? 0 : c,
          confidence: confidence,
          left: found.left, top: found.top, right: found.right, bottom: found.bottom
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
