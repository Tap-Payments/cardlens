// The React Native face of CardlensKit's CardlensCameraView.
//
// The camera, the text recognizer and when they run are all the camera
// view's (CardlensKit/Camera). This only hosts one, passes the props on, and
// sends each frame to JavaScript as `onFrameRead` — the lines it read and,
// when `detectsDigits` is on, the candidate digit boxes a card-trained model
// found in the same frame (CardDigitDetector). The caller decides what either
// means.
//
// CardlensKit is compiled into this module (Cardlens.podspec builds
// ios/**/*.swift), so its types need no import.

import ExpoModulesCore

final class CardlensView: ExpoView {
  let onFrameRead = EventDispatcher()

  private let camera = CardlensCameraView(frame: .zero)

  /// Loaded on first use, on the camera's video queue, and only when digits
  /// are wanted: the model costs memory, and time on every frame it reads.
  /// Nil if it failed to load, which leaves the text recognizer reading alone.
  private lazy var digitDetector: CardDigitDetector? = CardDigitDetector()

  required init(appContext: AppContext? = nil) {
    super.init(appContext: appContext)
    camera.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(camera)
    clipsToBounds = true

    camera.onFrameRead = { [weak self] frame in
      self?.onFrameRead(["lines": frame.lines, "digits": frame.digitCandidates])
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    camera.frame = bounds
  }

  func setActive(_ active: Bool) {
    camera.isActive = active
  }

  func setTorch(_ on: Bool) {
    camera.isTorchOn = on
  }

  func setDetectsDigits(_ detects: Bool) {
    guard detects else {
      camera.setDigitReader(nil)
      return
    }
    // Runs on the camera's video queue, the only place the detector is touched.
    camera.setDigitReader { [weak self] pixelBuffer, region in
      self?.digitDetector?.detect(in: pixelBuffer, region: region).map(\.dictionary) ?? []
    }
  }
}
