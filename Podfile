platform :ios, '12.0'
use_frameworks!
inhibit_all_warnings!

target 'IPTVLite' do
  # libVLC adds support for MKV, AVI, HEVC, MPEG-TS and other codecs that
  # AVPlayer cannot decode on iOS 12.
  pod 'MobileVLCKit', '3.3.17'
end

# Current-iOS build of the same app. Same sources, modern deployment target.
target 'IPTVLiteModern' do
  pod 'MobileVLCKit', '3.3.17'
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '12.0'
      config.build_settings['ENABLE_BITCODE'] = 'NO'
      config.build_settings['ENABLE_USER_SCRIPT_SANDBOXING'] = 'NO'
    end
  end
end
