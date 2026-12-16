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
  # SumUp iOS SDK: a single binary xcframework (Tap to Pay + Bluetooth card reader).
  # SumUp dropped CocoaPods in 7.2.0 and publishes the xcframework only inside its
  # Swift package repo. React Native's spm_dependency does not embed the dynamic
  # framework in the app (dyld crash at launch) and clones ~500 MB of git history,
  # so the xcframework is fetched once from the release tag and vendored instead.
  # Bump the version here; the next `pod install` downloads it again.
  sumup_sdk_version = '7.3.0'
  vendor_dir = File.join(File.dirname(__FILE__), 'vendor')
  stamp = File.join(vendor_dir, '.sumup-sdk-version')
  unless File.exist?(stamp) && File.read(stamp).strip == sumup_sdk_version
    require 'fileutils'
    FileUtils.rm_rf(vendor_dir)
    FileUtils.mkdir_p(vendor_dir)
    url = "https://codeload.github.com/sumup/sumup-ios-sdk/tar.gz/refs/tags/v#{sumup_sdk_version}"
    Pod::UI.puts "[SumUpTapToPay] Downloading SumUpSDK #{sumup_sdk_version}"
    fetched = system('/bin/sh', '-c',
      %(curl -fsSL "#{url}" | tar -xzf - -C "#{vendor_dir}" --strip-components=1 "sumup-ios-sdk-#{sumup_sdk_version}/SumUpSDK.xcframework"))
    unless fetched && File.directory?(File.join(vendor_dir, 'SumUpSDK.xcframework'))
      FileUtils.rm_rf(vendor_dir)
      raise "[SumUpTapToPay] Could not download SumUpSDK #{sumup_sdk_version} from #{url}"
    end
    File.write(stamp, sumup_sdk_version)
  end
  s.vendored_frameworks = 'vendor/SumUpSDK.xcframework'

  # Both the Expo bridge (SumUpTapToPayModule) and the native facade (SumUpManager)
  # live directly in this folder.
  s.source_files = '*.swift'

  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES'
  }
end
