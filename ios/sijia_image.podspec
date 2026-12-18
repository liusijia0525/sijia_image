#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint sijia_image.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'sijia_image'
  s.version          = '1.0.0'
  s.summary          = 'Flutter image widget with native Texture and Bytes rendering.'
  s.description      = <<-DESC
Decodes images on the native side and displays them through Texture or Bytes Image.
                       DESC
  s.homepage         = 'https://github.com/liusijia0525/sijia_image'
  s.license          = { :file => '../LICENSE' }
  s.author           = 'sijia'
  s.source           = { :path => '.' }
  s.source_files = 'Classes/**/*'
  s.public_header_files = 'Classes/**/*.h'
  s.dependency 'Flutter'
  s.dependency 'sijia_base_kit'
  s.platform = :ios, '15.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
end
