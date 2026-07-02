Pod::Spec.new do |s|
  s.name             = 'SumUpTapToPay'
  s.module_name      = 'SumUpTapToPay'
  s.version          = '1.0.0'
  s.summary          = 'SumUp Tap to Pay Expo module'
  s.description      = 'Expo module exposing SumUp Tap to Pay on iPhone + the Bluetooth card reader to React Native.'
  s.license          = { :type => 'MIT' }
  s.author           = { 'AE ENSSAT' => 'dev@aee.local' }
  s.homepage         = 'https://github.com/AE-ENSSAT/sumup-tap-to-pay-sdk-react-native'
  s.platforms        = { :ios => '16.0' }
  s.swift_version    = '5.9'
  s.source           = { :path => '.' }
  s.static_framework = true

  s.dependency 'ExpoModulesCore'
  # SumUp iOS SDK — single binary xcframework: Tap to Pay + Bluetooth card reader.
  s.dependency 'SumUpSDK', '~> 7.1'

  # Both the Expo bridge (SumUpTapToPayModule) and the native facade (SumUpManager)
  # live directly in this folder.
  s.source_files = '**/*.swift'

  # The SumUp xcframework ships no arm64 iOS-Simulator slice — exclude it so the
  # pod (and the app target) link for the simulator on Apple Silicon. Real-device
  # builds are unaffected (Tap to Pay / Bluetooth need hardware anyway).
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'arm64'
  }
  s.user_target_xcconfig = {
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'arm64'
  }
end
