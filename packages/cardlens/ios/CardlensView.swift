// The React Native face of CardlensKit's CardlensCameraView.
//
// The camera, the text recognizer and when they run are all the camera
// view's (CardlensKit/Camera). This only hosts one, passes the props on, and
// sends each frame to JavaScript as `onFrameRead` — the lines it read and,
// when `detectsDigits` is on (the default), the candidate digit boxes the
// kit's card-trained model found in the same frame (CardDigitModel). The
// caller (cardlens-core) decides what either means.
//
// CardlensKit is compiled into this module (Cardlens.podspec builds
// ios/**/*.swift), so its types need no import, and the frame's internal
// digit boxes are this module's to send.

import ExpoModulesCore

final class CardlensView: ExpoView {
  let onFrameRead = EventDispatcher()

  private let camera = CardlensCameraView(frame: .zero)

  required init(appContext: AppContext? = nil) {
    super.init(appContext: appContext)
    camera.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(camera)
    clipsToBounds = true

    camera.onFrameRead = { [weak self] frame in
      let digits = frame.digits.map { box -> [String: Any] in
        [
          "digit": box.digit, "confidence": box.confidence,
          "left": box.left, "top": box.top, "right": box.right, "bottom": box.bottom,
        ]
      }
      self?.onFrameRead(["lines": frame.lines, "digits": digits])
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
    camera.detectsDigits = detects
  }
}
