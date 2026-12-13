Pod::Spec.new do |s|
  s.name             = 'atomic_sdk_flutter'
  s.version          = '1.0.0'
  s.summary          = 'Atomic SDK for Flutter (iOS and Android).'
  s.description      = <<-DESC
  Atomic SDK for Flutter (iOS and Android).
                       DESC
  s.homepage         = 'https://atomic.io'
  s.license          = { :type => 'Commercial', :text => ' ' }
  s.authors          = 'Atomic.io Limited'
  s.source           = { :path => '.' }
  s.source_files = 'atomic_sdk_flutter/Sources/**/*.swift'
  s.swift_version = '5.0'
  s.dependency 'Flutter'
  s.dependency 'AtomicCards', '26.3.1'
  s.platform = :ios, '16.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }

  # Privacy Manifest file (copied from https://github.com/atomic-app/action-cards-ios-sdk/blob/develop/ActionCardsSDK/ActionCardsSDK/PrivacyInfo.xcprivacy)
  s.resource_bundles = {'atomic_sdk_flutter_privacy' => ['atomic_sdk_flutter/Sources/atomic_sdk_flutter/Resources/PrivacyInfo.xcprivacy']}
end
