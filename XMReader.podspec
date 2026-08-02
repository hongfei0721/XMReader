Pod::Spec.new do |s|
  s.name             = 'XMReader'
  s.version          = '0.1.0'
  s.summary          = 'An Objective-C reader for EPUB, TXT, DOCX, PDF, and optional MOBI/AZW3.'
  s.description      = <<-DESC
XMReader normalizes reflowable documents into HTML and paginates them with
DTCoreText. PDF keeps its fixed layout through PDFKit. The optional MOBI
subspec uses libmobi for DRM-free MOBI7 and KF8/AZW3 documents.
                       DESC
  s.homepage         = 'https://github.com/hongfei0721/XMReader'
  s.license          = { :type => 'MIT', :file => 'LICENSE' }
  s.author           = { 'hongfei0721' => 'hongfei0721@users.noreply.github.com' }
  s.source           = { :git => 'https://github.com/hongfei0721/XMReader.git',
                         :tag => s.version.to_s }
  s.platform         = :ios, '14.0'
  s.requires_arc     = true
  s.default_subspecs = 'Core'
  s.preserve_paths   = ['THIRD_PARTY_NOTICES.md', 'LICENSES/*']

  s.subspec 'Core' do |core|
    core.source_files = 'XMReader/Classes/**/*.{h,m}'
    core.exclude_files = 'XMReader/Classes/Parsers/XMMOBIParser.{h,m}'
    core.public_header_files = 'XMReader/Classes/Public/*.h'
    core.dependency 'DTCoreText', '1.6.28'
    core.dependency 'DTFoundation/DTZipArchive', '1.7.19'
    core.frameworks = 'UIKit', 'CoreText', 'CoreGraphics', 'QuartzCore', 'ImageIO', 'PDFKit'
    core.libraries = 'z'
  end

  s.subspec 'MOBI' do |mobi|
    mobi.dependency 'XMReader/Core'
    mobi.source_files = [
      'XMReader/Classes/Parsers/XMMOBIParser.{h,m}',
      'XMReader/Vendor/libmobi/*.h',
      'XMReader/Vendor/libmobi/{buffer,compression,debug,index,memory,meta,opf,parse_rawml,read,structure,util,xmlwriter}.c'
    ]
    mobi.private_header_files = [
      'XMReader/Classes/Parsers/XMMOBIParser.h',
      'XMReader/Vendor/libmobi/*.h'
    ]
    mobi.preserve_paths = [
      'XMReader/Vendor/libmobi/COPYING',
      'XMReader/Vendor/libmobi/AUTHORS'
    ]
    mobi.pod_target_xcconfig = {
      'GCC_C_LANGUAGE_STANDARD' => 'c99',
      'GCC_PREPROCESSOR_DEFINITIONS' =>
        '$(inherited) XMREADER_HAS_MOBI=1 _DARWIN_C_SOURCE=1 USE_XMLWRITER=1'
    }
    mobi.libraries = 'z'
  end

  s.test_spec 'Tests' do |test|
    test.source_files = 'Tests/**/*.{h,m}'
    test.resources = 'Tests/Fixtures/*'
    test.frameworks = 'XCTest'
    test.dependency 'XMReader/MOBI'
  end
end
