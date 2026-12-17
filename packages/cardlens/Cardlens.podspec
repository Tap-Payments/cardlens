require 'json'

package = JSON.parse(File.read(File.join(__dir__, 'package.json')))

# At the package root, beside src/ and android/, so all three are one npm
# package. The card digit model iOS runs is CardlensKit's: compiled for Core ML
# in ios/CardlensKit/Resources (Android runs models/ssd_ocr.tflite, the same
# weights).
Pod::Spec.new do |s|
  s.name           = 'Cardlens'
  s.version        = package['version']
  s.summary        = package['description']
  s.license        = package['license']
  s.author         = package['author']
  s.homepage       = 'https://github.com/tap-payments/cardlens'
  s.platforms      = { :ios => '16.4' }
  s.swift_version  = '5.9'
  s.source         = { :git => 'https://github.com/tap-payments/cardlens.git', :tag => "v#{s.version}" }
  s.static_framework = true

  s.dependency 'ExpoModulesCore'
  s.frameworks = 'AVFoundation', 'Vision', 'CoreImage', 'CoreML'

  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'SWIFT_COMPILATION_MODE' => 'wholemodule'
  }

  s.source_files = 'ios/**/*.swift'
  # A bundle of its own, found by name at runtime (CardDigitModel), so the
  # model's path does not depend on how the pod is linked.
  s.resource_bundles = { 'CardlensModels' => ['ios/CardlensKit/Resources/SSDOcr.mlmodelc'] }
end
