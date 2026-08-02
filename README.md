# XMReader

English | [简体中文](README.zh-CN.md)

[![CocoaPods](https://img.shields.io/cocoapods/v/XMReader.svg?style=flat)](https://cocoapods.org/pods/XMReader)
[![Platform](https://img.shields.io/badge/platform-iOS%2014%2B-4c8bf5.svg)](https://github.com/hongfei0721/XMReader)
[![Objective-C](https://img.shields.io/badge/language-Objective--C-438eff.svg)](https://github.com/hongfei0721/XMReader)
[![CI](https://github.com/hongfei0721/XMReader/actions/workflows/ci.yml/badge.svg)](https://github.com/hongfei0721/XMReader/actions/workflows/ci.yml)
[![License](https://img.shields.io/badge/Core-MIT-blue.svg)](LICENSE)

**A native Objective-C document reader for iOS 14+ with EPUB, TXT, DOCX, PDF, and optional DRM-free MOBI/AZW3 support.**

XMReader gives existing Objective-C apps one API for importing and reading local documents. Reflowable formats become chapter HTML and are paginated with DTCoreText; PDF files retain their fixed layout through PDFKit.

<p align="center">
  <img src="docs/assets/demo.gif" width="360" alt="XMReader pagination, table of contents, and theme switching demo">
</p>

## At a glance

| Format | Rendering path | Included by default |
|---|---|:---:|
| EPUB 2/3 | Reflowable HTML + DTCoreText | ✅ |
| TXT | Encoding detection, chapter splitting + DTCoreText | ✅ |
| DOCX | OOXML to semantic HTML + DTCoreText | ✅ |
| PDF | Fixed layout with PDFKit | ✅ |
| MOBI / AZW3 | DRM-free MOBI7 and KF8 through libmobi | Optional |

Highlights:

- Objective-C-first API designed for existing iOS codebases
- Page turning, table of contents, themes, font sizing, progress, and automatic restoration
- Reading positions stored as chapter and UTF-16 character offsets, so layout changes do not lose the reader's place
- EPUB spine ordering with EPUB 2 NCX and EPUB 3 navigation support
- TXT encoding detection for UTF-8, UTF-16, GB18030, Big5, Shift-JIS, and Windows-1252
- DOCX text, headings, common run styles, links, images, and flattened table content
- SHA-256 content cache and cancellable document imports
- ZIP path validation and extraction, parser, and memory limits for untrusted documents

## Installation

XMReader is available on [CocoaPods](https://cocoapods.org/pods/XMReader):

```ruby
platform :ios, '14.0'

target 'YourApp' do
  use_frameworks!
  pod 'XMReader', '~> 0.1.0'
end
```

The default `Core` installation supports EPUB, TXT, DOCX, and PDF and follows the MIT/BSD license chain.

DRM-free MOBI and AZW3 support is intentionally opt-in because it vendors LGPL-3.0-or-later libmobi:

```ruby
pod 'XMReader/MOBI', '~> 0.1.0'
```

Before distributing an app with `XMReader/MOBI`, review [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and the LGPL relinking requirements.

## Quick start

```objective-c
#import <XMReader/XMReader.h>

NSURL *fileURL = /* local epub/txt/docx/pdf/mobi/azw3 URL */;

[[XMReaderService sharedService] openDocumentAtURL:fileURL
                                         completion:^(XMBook *book, NSError *error) {
    if (!book) {
        NSLog(@"Open failed: %@", error);
        return;
    }

    XMReaderConfiguration *configuration = [XMReaderConfiguration defaultConfiguration];
    configuration.fontSize = 19.0;
    configuration.theme = XMReaderThemeSepia;

    XMReaderViewController *reader =
        [[XMReaderViewController alloc] initWithBook:book configuration:configuration];
    [self presentViewController:reader animated:YES completion:nil];
}];
```

Document imports return an `NSProgress` object and can be cancelled:

```objective-c
NSProgress *progress = [[XMReaderService sharedService]
    openDocumentAtURL:fileURL completion:^(XMBook *book, NSError *error) {
        // ...
    }];
[progress cancel];
```

## Screenshots

| Reading | Table of contents | Night mode |
|:---:|:---:|:---:|
| <img src="docs/assets/reading.png" width="240" alt="Sepia reading screen"> | <img src="docs/assets/table-of-contents.png" width="240" alt="Table of contents"> | <img src="docs/assets/night-mode.png" width="240" alt="Night reading theme"> |

## Architecture

```text
XMReaderService
  ├─ XMEPUBParser ─┐
  ├─ XMTXTParser   │
  ├─ XMDOCXParser ├─> XMBook / XMChapter ─> DTCoreText ─> XMTextLayout
  ├─ XMMOBIParser ┘                                └─> UIPageViewController
  └─ XMPDFParser ─────> PDFDocument ──────────────────> PDFView
```

XMReader pins the Objective-C-compatible `DTCoreText 1.6.28` and `DTFoundation 1.7.19` releases. DTCoreText 2.x moved to Swift and is not used by this Objective-C-focused project.

## Format boundaries

| Format | Supported | Explicitly not supported |
|---|---|---|
| EPUB | EPUB 2/3 reflowable documents, spine, NCX/nav, CSS, images | DRM, pixel-equivalent fixed layout, remote resources |
| TXT | Multiple encodings, automatic chapter splitting, long-document chunking | Files whose encoding cannot be decoded without loss |
| DOCX | Common body/headings/run styles, links, images, flattened table content | Macros, OLE, charts/SmartArt, exact equation layout, encrypted DOCX |
| PDF | Original pages, outline, horizontal page turning | Password-protected PDF, forced novel-style text reflow |
| MOBI/AZW3 | DRM-free MOBI7, PalmDOC, HUFF/CDIC, KF8/AZW3 | DRM, KFX, Topaz, AZW4 Print Replica, fixed-layout Kindle equivalence |

DOCX conversion targets semantic, continuous reading rather than pixel-perfect Word rendering. PDF takes the opposite approach and preserves the original page layout.

## Demo

```bash
cd Example
pod install
open XMReaderDemo.xcworkspace
```

The demo uses the system document picker and accepts all supported formats.

## Validation

```bash
# Core integration
pod lib lint XMReader.podspec --subspec=Core --skip-tests

# All formats and parser tests
pod lib lint XMReader.podspec --no-subspecs --test-specs=Tests

# Portable fixture and vendored libmobi checks
./scripts/validate.sh
```

CI also builds the demo on an iOS Simulator. Test fixtures cover EPUB ordering and navigation, TXT boundaries and escaping, DOCX relationships and styles, PDF outlines, MOBI compression and KF8, DRM rejection, and malformed ZIP inputs.

## Contributing

Issues and pull requests are welcome. See the [roadmap](ROADMAP.md), [changelog](CHANGELOG.md), and [contribution guide](CONTRIBUTING.md) for current priorities, development workflow, and validation commands.

## License and provenance

XMReader-owned code is MIT licensed. DTCoreText and DTFoundation are BSD 2-Clause. The optional `XMReader/MOBI` subspec vendors LGPL-3.0-or-later libmobi; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for exact versions and obligations.

The high-level separation of book, chapter, and reading-session responsibilities was informed by XDSReader. XMReader is a clean-room implementation and does not copy XDSReader source code or assets.
