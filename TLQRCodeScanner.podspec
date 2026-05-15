#
# Be sure to run `pod lib lint QRCodeScanner.podspec' to ensure this is a
# valid spec before submitting.
#
# Any lines starting with a # are optional, but their use is encouraged
# To learn more about a Podspec see https://guides.cocoapods.org/syntax/podspec.html
#

Pod::Spec.new do |s|
  s.name             = 'TLQRCodeScanner'
  s.version          = '0.1.0'
  s.summary          = 'A lightweight QR code and barcode scanner for iOS.'

  s.description      = <<-DESC
TLQRCodeScanner is a lightweight iOS library for scanning QR codes and barcodes
using AVFoundation. It supports 11 barcode formats, photo library recognition,
flashlight toggle, and provides a clean delegate-based API.
                       DESC

  s.homepage         = 'https://github.com/tang335976123/QRCodeScanner'
  # s.screenshots     = 'www.example.com/screenshots_1', 'www.example.com/screenshots_2'
  s.license          = { :type => 'MIT', :file => 'LICENSE' }
  s.author           = { 'tang335976123' => '857258218@qq.com' }
  s.source           = { :git => 'https://github.com/tang335976123/QRCodeScanner.git', :tag => s.version.to_s }
  # s.social_media_url = 'https://twitter.com/<TWITTER_USERNAME>'

  s.ios.deployment_target = '14.0'
  s.swift_version = '5.0'

  s.source_files = 'QRCodeScanner/Classes/**/*'

  # s.resource_bundles = {
  #   'QRCodeScanner' => ['QRCodeScanner/Assets/*.png']
  # }

  # s.public_header_files = 'Pod/Classes/**/*.h'
  s.frameworks = 'AVFoundation', 'PhotosUI', 'AudioToolbox'
end
