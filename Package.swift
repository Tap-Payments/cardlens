// swift-tools-version: 5.9
//
// CardlensKit for Swift Package Manager: the scanner for a plain iOS app, with
// no React Native in it.
//
// At the repository root because Swift Package Manager only reads a manifest
// there. The sources live inside the React Native package
// (packages/cardlens/ios/CardlensKit) so that npm ships them too,
// and Cardlens.podspec builds them into React Native apps from the same files:
// one copy of the code, whichever way it is installed.

import PackageDescription

let package = Package(
  name: "CardlensKit",
  platforms: [.iOS(.v15)],
  products: [
    .library(name: "CardlensKit", targets: ["CardlensKit"]),
  ],
  targets: [
    .target(
      name: "CardlensKit",
      path: "packages/cardlens/ios/CardlensKit",
      // The card digit model, already compiled for Core ML
      // (scripts/coreml/convert-digit-model.py): copied as it is.
      resources: [.copy("Resources/SSDOcr.mlmodelc")]
    ),
    // Outside ios/ on purpose: Cardlens.podspec builds every Swift file under
    // ios/ into React Native apps, and XCTest would break their builds. The
    // cases are cardlens-core's (packages/core/fixtures), shared with its
    // TypeScript tests. Run with xcodebuild on an iOS simulator: the kit uses
    // UIKit, so `swift test` on the Mac cannot build it.
    .testTarget(
      name: "CardlensKitTests",
      dependencies: ["CardlensKit"],
      path: "Tests/CardlensKitTests"
    ),
  ]
)
