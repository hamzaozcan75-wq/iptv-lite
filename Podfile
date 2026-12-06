platform :ios, '12.0'
use_frameworks!
inhibit_all_warnings!

target 'IPTVLite' do
  # libVLC 3.0.24 + FFmpeg 8.1: current video/audio decoders bundled inside the
  # app, so no separate VLC app is needed. The 3.7.5 framework still ships an
  # iOS 9.0 slice, therefore it keeps working on the iOS 12 iPad Air.
  pod 'MobileVLCKit', '3.7.5'
end

# Current-iOS build of the same app. Same sources, modern deployment target.
target 'IPTVLiteModern' do
  pod 'MobileVLCKit', '3.7.5'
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
