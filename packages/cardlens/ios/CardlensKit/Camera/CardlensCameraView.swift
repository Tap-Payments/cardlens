// A live back-camera preview that reads the text in front of it.
//
// Vision's VNRecognizeTextRequest on every frame the recognizer is free for,
// limited to the part of the frame the user can actually see: the preview
// fills the view (aspect-fill), so the camera sees more than the view shows,
// and a line outside the view is a line the user did not point at.
//
// It knows nothing about cards: it hands over the lines it read, in reading
// order — on every frame it reads, with none when it saw no text. The caller
// decides what they mean (CardScanner, or cardlens-core in a React Native
// app).
//
// The camera runs only while the view is in a window: a screen pushed over
// this one takes it out of the window, which stops the session, and coming
// back starts it again. Permission is the caller's: show this once camera
// access is granted. With no camera (the simulator) it shows nothing.
//
// A plain UIView, with no React Native in it. The React Native CardlensView
// hosts one and passes its frames on to JavaScript.

import AVFoundation
import UIKit
import Vision

public final class CardlensCameraView: UIView, AVCaptureVideoDataOutputSampleBufferDelegate {
  /// Called on the main queue with what each frame read.
  public var onFrameRead: ((CardlensFrame) -> Void)?

  /// False keeps the preview live but stops reading frames — for the moment
  /// between a result and leaving the screen. Defaults to true.
  public var isActive = true {
    didSet {
      let active = isActive
      videoQueue.async { self.readsFrames = active }
    }
  }

  /// The back camera's torch, for a card in poor light or with low-contrast
  /// embossing. Kept on across the camera stopping and starting while another
  /// screen covers this one. Ignored on a camera with no torch. Defaults to false.
  public var isTorchOn = false {
    didSet {
      let on = isTorchOn
      sessionQueue.async {
        self.wantsTorch = on
        self.applyTorch()
      }
    }
  }

  /// More work on the same frame, for the React Native module's card digit
  /// model: given the frame and its visible region, it returns the digit
  /// candidates that ride along in the frame. Runs on the video queue, so set
  /// it with `setDigitReader`, which hops there.
  typealias DigitReader = (CVPixelBuffer, CGRect) -> [[String: Any]]

  private let session = AVCaptureSession()
  private let previewLayer: AVCaptureVideoPreviewLayer

  /// Configuration, start and stop. AVCaptureSession calls block, so never main.
  private let sessionQueue = DispatchQueue(label: "dev.cardlens.session")
  /// Frames and recognition. Recognition runs synchronously here, so frames
  /// that arrive while it is busy are dropped (`alwaysDiscardsLateVideoFrames`).
  private let videoQueue = DispatchQueue(label: "dev.cardlens.video")

  /// Touched on sessionQueue only.
  private var isConfigured = false
  /// Whether the view is in a window and so wants the camera. sessionQueue only.
  private var wantsRunning = false
  /// The camera, once configured, and whether the caller wants its torch on.
  /// sessionQueue only.
  private var device: AVCaptureDevice?
  private var wantsTorch = false
  /// Copies the frame callback reads, written on videoQueue only.
  private var viewSize = CGSize.zero
  private var readsFrames = true
  private var digitReader: DigitReader?

  override public init(frame: CGRect) {
    previewLayer = AVCaptureVideoPreviewLayer(session: session)
    super.init(frame: frame)
    previewLayer.videoGravity = .resizeAspectFill
    layer.addSublayer(previewLayer)
    clipsToBounds = true

    // An interruption (a call, another app taking the camera, backgrounding)
    // resumes on its own. A runtime error — media services reset, a failed
    // device — stops the session for good, so start it again if the screen
    // is still showing. Selector-based, so it is removed with the view.
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(sessionRuntimeError),
      name: AVCaptureSession.runtimeErrorNotification,
      object: session
    )
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("CardlensCameraView is made in code")
  }

  @objc private func sessionRuntimeError(_ notification: Notification) {
    sessionQueue.async {
      if self.wantsRunning && !self.session.isRunning {
        self.session.startRunning()
        self.applyTorch()
      }
    }
  }

  /// Sets or clears the extra per-frame work, on the queue that runs it.
  func setDigitReader(_ reader: DigitReader?) {
    videoQueue.async { self.digitReader = reader }
  }

  /// The torch as the caller wants it. Only while the session runs: stopping
  /// the session turns the torch off, so start() applies it again. A camera
  /// with no torch is left alone. sessionQueue only.
  private func applyTorch() {
    guard session.isRunning, let device, device.hasTorch else { return }
    let mode: AVCaptureDevice.TorchMode = wantsTorch ? .on : .off
    guard device.torchMode != mode, device.isTorchModeSupported(mode),
          (try? device.lockForConfiguration()) != nil
    else { return }
    defer { device.unlockForConfiguration() }
    device.torchMode = mode
  }

  override public func layoutSubviews() {
    super.layoutSubviews()
    // A sublayer's frame change animates for 0.25s by default, so the first
    // layout would grow the picture in from a corner. It should just be there.
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    previewLayer.frame = bounds
    CATransaction.commit()
    let size = bounds.size
    videoQueue.async { self.viewSize = size }
  }

  override public func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil {
      start()
    } else {
      stop()
    }
  }

  // MARK: - Session

  private func start() {
    sessionQueue.async {
      self.wantsRunning = true
      if !self.isConfigured {
        self.isConfigured = self.configure()
      }
      if self.isConfigured && !self.session.isRunning {
        self.session.startRunning()
      }
      self.applyTorch()
    }
  }

  private func stop() {
    sessionQueue.async {
      self.wantsRunning = false
      if self.session.isRunning {
        self.session.stopRunning()
      }
    }
  }

  private func configure() -> Bool {
    guard let device = Self.backCamera(),
          let input = try? AVCaptureDeviceInput(device: device)
    else { return false }

    session.beginConfiguration()
    defer { session.commitConfiguration() }

    // 1080p: card digits are small, and Vision reads what the pixels hold.
    if session.canSetSessionPreset(.hd1920x1080) {
      session.sessionPreset = .hd1920x1080
    }

    guard session.canAddInput(input) else { return false }
    session.addInput(input)

    let output = AVCaptureVideoDataOutput()
    output.alwaysDiscardsLateVideoFrames = true
    output.videoSettings = [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
    ]
    output.setSampleBufferDelegate(self, queue: videoQueue)
    guard session.canAddOutput(output) else {
      // Take the input back out, or the next attempt fails at canAddInput —
      // the input is already there — and the camera never comes up.
      session.removeInput(input)
      return false
    }
    session.addOutput(output)

    // Rotate the buffers themselves upright, so Vision is handed a portrait
    // image with `.up` and the visible-band maths below has one meaning.
    if let connection = output.connection(with: .video) {
      Self.makePortrait(connection)
    }

    Self.configureFocus(device)
    self.device = device
    return true
  }

  /// A multi-camera device where there is one: it moves to the ultra-wide on
  /// its own when a card is held closer than the wide lens can focus, which
  /// on the Pro phones is about where people hold a card.
  private static func backCamera() -> AVCaptureDevice? {
    AVCaptureDevice.DiscoverySession(
      deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera],
      mediaType: .video,
      position: .back
    ).devices.first
  }

  private static func configureFocus(_ device: AVCaptureDevice) {
    guard (try? device.lockForConfiguration()) != nil else { return }
    defer { device.unlockForConfiguration() }

    // A virtual device starts at its widest lens (0.5×). Its first
    // switch-over factor is the wide lens — what a user expects as 1×.
    if let wide = device.virtualDeviceSwitchOverVideoZoomFactors.first {
      device.videoZoomFactor = CGFloat(truncating: wide)
    }
    if device.isFocusModeSupported(.continuousAutoFocus) {
      device.focusMode = .continuousAutoFocus
    }
    if device.isAutoFocusRangeRestrictionSupported {
      device.autoFocusRangeRestriction = .near
    }
  }

  private static func makePortrait(_ connection: AVCaptureConnection) {
    if #available(iOS 17.0, *) {
      if connection.isVideoRotationAngleSupported(90) {
        connection.videoRotationAngle = 90
      }
    } else if connection.isVideoOrientationSupported {
      connection.videoOrientation = .portrait
    }
  }

  // MARK: - Frames

  public func captureOutput(
    _ output: AVCaptureOutput,
    didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard readsFrames, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    // Language correction "fixes" digit runs and surnames into dictionary
    // words; a card is neither prose nor in a dictionary.
    request.usesLanguageCorrection = false
    let visible = Self.visibleRegion(
      image: CGSize(
        width: CVPixelBufferGetWidth(pixelBuffer),
        height: CVPixelBufferGetHeight(pixelBuffer)
      ),
      view: viewSize
    )
    request.regionOfInterest = visible

    let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
    guard (try? handler.perform([request])) != nil else { return }

    // Sent even when empty: a frame with nothing in it is how the caller
    // learns the card has left the view.
    let lines = Self.readingOrder(request.results ?? [])
    // The same visible band. Centred, so it reads the same with Vision's
    // bottom-left origin as with a top-left one.
    let digits = digitReader?(pixelBuffer, visible) ?? []
    let frame = CardlensFrame(lines: lines, digitCandidates: digits)

    DispatchQueue.main.async {
      self.onFrameRead?(frame)
    }
  }

  /// The part of the image an aspect-filled view shows, normalised. Centred
  /// on both axes, so Vision's bottom-left origin changes nothing.
  private static func visibleRegion(image: CGSize, view: CGSize) -> CGRect {
    guard image.width > 0, image.height > 0, view.width > 0, view.height > 0 else {
      return CGRect(x: 0, y: 0, width: 1, height: 1)
    }
    let scale = max(view.width / image.width, view.height / image.height)
    let width = min(1, view.width / scale / image.width)
    let height = min(1, view.height / scale / image.height)
    return CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
  }

  /// Top to bottom, and left to right within a row. A row is every
  /// observation whose centre is within half a line height of the row's
  /// first: a card number printed in groups can come back as several
  /// observations on one line, and their order is what makes it a number.
  private static func readingOrder(_ observations: [VNRecognizedTextObservation]) -> [String] {
    // Vision's origin is bottom-left: a larger midY is higher on the card.
    let byHeight = observations.sorted { $0.boundingBox.midY > $1.boundingBox.midY }

    var rows: [[VNRecognizedTextObservation]] = []
    for observation in byHeight {
      if let first = rows.last?.first,
         first.boundingBox.midY - observation.boundingBox.midY < first.boundingBox.height / 2 {
        rows[rows.count - 1].append(observation)
      } else {
        rows.append([observation])
      }
    }

    return rows.flatMap { row in
      row
        .sorted { $0.boundingBox.minX < $1.boundingBox.minX }
        .compactMap { $0.topCandidates(1).first?.string }
    }
  }
}

/// What the camera read in one frame.
public struct CardlensFrame {
  /// Every line read in the frame, top to bottom, left to right. Empty when it held no text.
  public let lines: [String]
  /// The React Native module's card digit model candidates in the same frame,
  /// empty unless it set a digit reader.
  let digitCandidates: [[String: Any]]
}
