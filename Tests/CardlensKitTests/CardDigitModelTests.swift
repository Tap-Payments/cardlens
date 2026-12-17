// CardDigitModel with the real model: that the installer shipped it where it
// is looked for, and that it reads a card number from a frame. The cards are
// drawn, so no real card is ever in the repository — the same kind of cards
// scripts/coreml/convert-digit-model.py checks the conversion with.

import CoreVideo
import UIKit
import XCTest

@testable import CardlensKit

final class CardDigitModelTests: XCTestCase {
  private var model: CardDigitModel!

  override func setUpWithError() throws {
    model = try XCTUnwrap(CardDigitModel(), "the card digit model is not in the package's resources")
  }

  func testReadsFlatDigits() throws {
    let frame = try drawCard("4242 4242 4242 4242", background: .init(red: 0.12, green: 0.16, blue: 0.27, alpha: 1),
                             ink: .init(white: 0.94, alpha: 1))
    XCTAssertEqual(readCardDigits(model.detect(in: frame, region: CGRect(x: 0, y: 0, width: 1, height: 1))),
                   "4242424242424242")
  }

  func testReadsRaisedDigits() throws {
    let frame = try drawCard("4000 0566 5566 5556", background: .init(white: 0.59, alpha: 1),
                             ink: .init(white: 0.79, alpha: 1), raised: true)
    XCTAssertEqual(readCardDigits(model.detect(in: frame, region: CGRect(x: 0, y: 0, width: 1, height: 1))),
                   "4000056655665556")
  }

  func testReadsOnlyTheRegionItIsGiven() throws {
    // The card in the middle half of a taller frame, as the camera's visible band.
    let frame = try drawCard("5555 5555 5555 4444", background: .init(white: 0.88, alpha: 1),
                             ink: .init(white: 0.12, alpha: 1), padding: 375)
    let band = CGRect(x: 0, y: 0.25, width: 1, height: 0.5)
    XCTAssertEqual(readCardDigits(model.detect(in: frame, region: band)), "5555555555554444")
  }

  func testFindsNoDigitsInAPlainFrame() throws {
    let frame = try drawCard("", background: .init(white: 0.5, alpha: 1), ink: .white)
    XCTAssertEqual(model.detect(in: frame, region: CGRect(x: 0, y: 0, width: 1, height: 1)), [])
  }

  /// A card at the model's 2× size (1200 × 750), with `padding` points of
  /// background above and below it, as a BGRA frame like the camera's.
  private func drawCard(
    _ number: String, background: UIColor, ink: UIColor, raised: Bool = false, padding: CGFloat = 0
  ) throws -> CVPixelBuffer {
    let size = CGSize(width: 1200, height: 750 + padding * 2)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
      background.setFill()
      UIRectFill(CGRect(origin: .zero, size: size))
      // About 80% of the card's width, from a margin, as cards print it.
      let font = UIFont(name: "Courier-Bold", size: 80)!
      let origin = CGPoint(x: 110, y: padding + 380)
      if raised {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        background.getRed(&r, green: &g, blue: &b, alpha: &a)
        let shadow = UIColor(red: max(0, r - 0.27), green: max(0, g - 0.27), blue: max(0, b - 0.27), alpha: 1)
        let light = UIColor(red: min(1, r + 0.24), green: min(1, g + 0.24), blue: min(1, b + 0.24), alpha: 1)
        (number as NSString).draw(at: CGPoint(x: origin.x + 4, y: origin.y + 4),
                                  withAttributes: [.font: font, .foregroundColor: shadow])
        (number as NSString).draw(at: CGPoint(x: origin.x - 2, y: origin.y - 2),
                                  withAttributes: [.font: font, .foregroundColor: light])
      }
      (number as NSString).draw(at: origin, withAttributes: [.font: font, .foregroundColor: ink])
    }
    let cgImage = try XCTUnwrap(image.cgImage)

    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(kCFAllocatorDefault, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA,
                        [kCVPixelBufferCGImageCompatibilityKey: true] as CFDictionary, &buffer)
    let frame = try XCTUnwrap(buffer)
    CVPixelBufferLockBaseAddress(frame, [])
    defer { CVPixelBufferUnlockBaseAddress(frame, []) }
    let context = try XCTUnwrap(CGContext(
      data: CVPixelBufferGetBaseAddress(frame),
      width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
      bytesPerRow: CVPixelBufferGetBytesPerRow(frame), space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    ))
    context.draw(cgImage, in: CGRect(origin: .zero, size: size))
    return frame
  }
}
