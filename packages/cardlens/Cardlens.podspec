require 'json'

package = JSON.parse(File.read(File.join(__dir__, 'package.json')))

# At the package root, not in ios/, so the pod can reach models/: the card
# digit model is one file shared with Android (whose build.gradle adds the
# same folder to its assets), and CocoaPods only takes files under the pod's
# own root.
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
  # Runs models/ssd_ocr.tflite. The same model and runtime as Android, so
  # both platforms decode the same outputs the same way.
  s.dependency 'TensorFlowLiteSwift', '2.17.0'
  s.frameworks = 'AVFoundation', 'Vision', 'CoreImage'

  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'SWIFT_COMPILATION_MODE' => 'wholemodule'
  }

  s.source_files = 'ios/**/*.swift'
  # A bundle of its own, found by name at runtime (CardDigitDetector), so the
  # model's path does not depend on how the pod is linked.
  s.resource_bundles = { 'CardlensModels' => ['models/*.tflite'] }
end
