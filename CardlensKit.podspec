require 'json'

# CardlensKit for CocoaPods: the scanner for a plain iOS app, with no React
# Native in it. React Native apps do not install this pod: Cardlens.podspec
# builds the same files (ios/CardlensKit) into the React Native module itself.
#
# At the repository root, beside Package.swift, so both read the sources from
# the same place. Versioned with the npm package, and released from the same
# tag (v<version>).
#
# Not on the CocoaPods trunk, which became read-only on 2 December 2026: an
# app installs it from the tag, with `pod 'CardlensKit', :git => …, :tag => …`.

package = JSON.parse(File.read(File.join(__dir__, 'packages', 'cardlens', 'package.json')))

Pod::Spec.new do |s|
  s.name           = 'CardlensKit'
  s.version        = package['version']
  s.summary        = 'Experimental: on-device payment card scanning for iOS: a camera view and the rules that read a card number, expiry and name from it.'
  s.license        = { :type => package['license'], :file => 'LICENSE' }
  s.author         = package['author']
  s.homepage       = 'https://github.com/tap-payments/cardlens'
  s.platforms      = { :ios => '15.0' }
  s.swift_version  = '5.9'
  s.source         = { :git => 'https://github.com/tap-payments/cardlens.git', :tag => "v#{s.version}" }

  s.frameworks     = 'AVFoundation', 'Vision', 'CoreImage', 'CoreML'
  s.source_files   = 'packages/cardlens/ios/CardlensKit/**/*.swift'
  # The card digit model, already compiled for Core ML. In a bundle of its own,
  # which CardDigitModel finds by name.
  s.resource_bundles = { 'CardlensKit' => ['packages/cardlens/ios/CardlensKit/Resources/SSDOcr.mlmodelc'] }
end
