// CardlensKit: payment card scanning for a plain iOS app.
//
// Two parts, filled in step by step:
//
//   Camera/   CardlensCameraView, a back-camera preview that reads the text in
//             front of it (moved here from the React Native CardlensView),
//             and CardDigitModel, which reads raised card digits
//   Resources/ the card digit model, compiled for Core ML
//   Scan/     CardScanner, the rules that turn what the camera read into a
//             card number, expiry and name (cardlens-core, in Swift)
//
// No React Native here. A plain iOS app installs it with Swift Package Manager
// (Package.swift) or CocoaPods (CardlensKit.podspec); a React Native app gets
// the same files built into the Cardlens module (Cardlens.podspec).

/// The library's namespace.
public enum CardlensKit {}
