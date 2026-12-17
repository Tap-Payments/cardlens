// Turns the frames a CardlensCameraView reads into one card.
//
// Every frame is read (CardText) and counted (CardTally). Once enough frames
// agree, the scan stops reading and hands the card back. What happens next —
// a haptic, showing the card over the camera, filling a form — is the app's.
// Call `reset()` to scan again.
//
// The Swift counterpart of @tap-payments/cardlens's useCardScanner: it only
// holds the running tally and calls the rules, which are all in CardText and
// CardTally.
//
//   let scanner = CardScanner()
//   camera.onFrameRead = { frame in
//     if let card = scanner.read(frame) { /* use card */ }
//   }
//
// Not thread-safe: use it from one queue. The camera's onFrameRead is called
// on the main queue.

import Foundation

/// The card a scan settled on. The number is always there; the others when they were read.
public struct ScannedCard: Equatable {
  /// Grouped in fours: `4242 4242 4242 4242`.
  public let number: String
  /// `MM/YY`.
  public let expiry: String?
  /// As printed.
  public let holderName: String?

  public init(number: String, expiry: String? = nil, holderName: String? = nil) {
    self.number = number
    self.expiry = expiry
    self.holderName = holderName
  }
}

public final class CardScanner {
  /// How far the scan has got.
  public enum Phase: Equatable {
    /// Nothing that looks like a card in view.
    case searching
    /// Card text in view, no number read yet.
    case analysing
    /// A number is being read, waiting for frames to agree.
    case reading
  }

  /// How long the read card is meant to stay on screen before it is used: the
  /// number, expiry and name drawn over the camera, long enough for the user
  /// to see what was read.
  public static let capturedHold: TimeInterval = 1

  public private(set) var phase: Phase = .searching
  /// The settled card, once there is one. Frames are ignored from then on.
  public private(set) var card: ScannedCard?

  private var tally = CardScanTally()

  public init() {}

  /// Counts one frame. Returns the card the frame that settled it, and nil
  /// before and after.
  @discardableResult
  public func read(_ frame: CardlensFrame) -> ScannedCard? {
    read(lines: frame.lines, detectedNumber: readCardDigits(frame.digits))
  }

  /// Counts one frame's lines, with the number a card digit model found in the
  /// same frame when there is one.
  @discardableResult
  func read(lines: [String], detectedNumber: String? = nil) -> ScannedCard? {
    guard card == nil else { return nil }

    let frameRead = withDetectedNumber(readCardText(lines), detectedNumber)
    tally = tallyCardScan(tally, frameRead)
    let settled = settledCardScan(tally)
    phase = settled == nil ? cardScanPhase(tally, frameRead) : .reading
    card = settled
    return settled
  }

  /// Forgets everything read, to scan again.
  public func reset() {
    tally = CardScanTally()
    phase = .searching
    card = nil
  }
}
