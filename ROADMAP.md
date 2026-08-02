# XMReader roadmap

XMReader focuses on reliable local document reading for existing Objective-C iOS applications. Items are ordered by user and contributor value rather than promised release dates.

## Near term

- Improve VoiceOver labels, Dynamic Type behavior, and accessibility test coverage.
- Add public customization hooks for reading chrome, typography, and page-transition behavior.
- Expand fixtures for real-world EPUB 3, DOCX, and malformed-document edge cases.
- Add parser and pagination performance benchmarks with documented memory budgets.

## Community priorities

- Investigate a maintainable Swift Package Manager distribution path for the Objective-C-compatible DTCoreText and DTFoundation dependency chain.
- Add English and Simplified Chinese Demo localization.
- Validate integration from both Objective-C and Swift host applications.
- Document migration recipes for apps replacing a custom or unmaintained reader.

## Format work

- Improve CSS coverage for reflowable EPUB documents.
- Preserve more semantic DOCX structures where they improve continuous reading.
- Expand DRM-free MOBI/KF8 fixture coverage without adding DRM circumvention.

## Explicitly out of scope

- DRM removal or circumvention.
- KFX, Topaz, and encrypted documents.
- Pixel-perfect conversion of Word documents into fixed pages.
- Reflowing PDF text into a novel layout.

Ideas and focused pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) before starting a large API or format change.
