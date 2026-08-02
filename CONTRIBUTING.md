# Contributing to XMReader

Thank you for helping improve XMReader.

## Before opening a pull request

1. Open an issue first for large API, format-support, or architecture changes.
2. Keep changes focused and preserve Objective-C compatibility with iOS 14+.
3. Add regression coverage for parser, pagination, or security fixes.
4. Do not include copyrighted books, personal documents, credentials, signing
   assets, or DRM-circumvention code.

## Development checks

Run the portable validation on any system with Python 3 and a C99 compiler:

```bash
./scripts/validate.sh
```

On macOS with Xcode and CocoaPods, run:

```bash
pod lib lint XMReader.podspec --no-subspecs --test-specs=Tests
pod lib lint XMReader.podspec --subspec=Core --skip-tests
pod install --project-directory=Example
xcodebuild build \
  -workspace Example/XMReaderDemo.xcworkspace \
  -scheme XMReaderDemo \
  -sdk iphonesimulator \
  CODE_SIGNING_ALLOWED=NO
```

## Licensing

By submitting a contribution to XMReader's original source, you agree that it
may be distributed under the repository's MIT License.

The vendored libmobi code and its regression fixtures remain under
LGPL-3.0-or-later. Changes to those files must preserve upstream attribution,
per-file notices, provenance, and the applicable license. Prefer proposing
general libmobi fixes upstream first.

## Pull request description

Explain what changed, why it changed, user-visible or compatibility impact,
and the checks you ran. Security-sensitive fixes should follow
[SECURITY.md](SECURITY.md) instead of being disclosed in a public issue.
