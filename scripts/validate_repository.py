#!/usr/bin/env python3
"""Fast repository checks that do not require Xcode."""

from __future__ import annotations

import collections
import pathlib
import plistlib
import re
import sys
import zipfile


ROOT = pathlib.Path(__file__).resolve().parents[1]


def fail(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    raise SystemExit(1)


def validate_dependencies() -> None:
    podspec = (ROOT / "XMReader.podspec").read_text()
    for required in (
        "DTCoreText', '1.6.28",
        "DTFoundation/DTZipArchive', '1.7.19",
        "s.platform         = :ios, '14.0'",
        "s.default_subspecs = 'Core'",
        "s.license          = { :type => 'MIT', :file => 'LICENSE' }",
        "test.dependency 'XMReader/MOBI'",
    ):
        if required not in podspec:
            fail(f"podspec is missing {required!r}")
    for forbidden in (
        "s.default_subspecs = 'Core', 'MOBI'",
        "MIT AND LGPL-3.0-or-later",
    ):
        if forbidden in podspec:
            fail(f"podspec still contains obsolete setting {forbidden!r}")


def validate_local_imports() -> None:
    source_files = list((ROOT / "XMReader").rglob("*.h")) + list((ROOT / "XMReader").rglob("*.m"))
    available = {path.name for path in source_files}
    pattern = re.compile(r'#import\s+"([^"]+)"')
    for source in source_files:
        for imported in pattern.findall(source.read_text(errors="replace")):
            if pathlib.Path(imported).name not in available:
                fail(f"{source.relative_to(ROOT)} imports missing local header {imported}")


def validate_implementations() -> None:
    implementations: dict[str, list[pathlib.Path]] = collections.defaultdict(list)
    pattern = re.compile(r"@implementation\s+([A-Za-z_][A-Za-z0-9_]*)")
    for source in (ROOT / "XMReader").rglob("*.m"):
        for name in pattern.findall(source.read_text(errors="replace")):
            implementations[name].append(source)
    duplicates = {name: paths for name, paths in implementations.items() if len(paths) > 1}
    if duplicates:
        fail(f"duplicate Objective-C implementations: {duplicates}")


def validate_artifacts() -> None:
    with (ROOT / "Example" / "XMReaderDemo" / "Info.plist").open("rb") as handle:
        plistlib.load(handle)
    fixtures = ROOT / "Tests" / "Fixtures"
    expected = {
        "fixture.epub",
        "fixture.docx",
        "oversized-relationship.docx",
        "escaped-text-limit.docx",
        "oversized-anchor.docx",
        "fixture.pdf",
        "unsafe-path.zip",
        "directory-entry.zip",
        "bad-crc.zip",
        "corrupt-deflate.zip",
        "overdeclared-output.zip",
        "trailing-eocd.zip",
        "sample-ncx.mobi",
        "sample-unicode-huffdic.mobi",
        "sample-unicode-uncompressed.mobi",
        "sample-drm-v1.mobi",
    }
    missing = expected - {path.name for path in fixtures.iterdir()}
    if missing:
        fail(f"missing fixtures: {sorted(missing)}")
    for name in (
        "fixture.epub",
        "fixture.docx",
        "oversized-relationship.docx",
        "escaped-text-limit.docx",
        "oversized-anchor.docx",
        "directory-entry.zip",
    ):
        with zipfile.ZipFile(fixtures / name) as archive:
            bad = archive.testzip()
            if bad:
                fail(f"{name} has a corrupt member: {bad}")
    with zipfile.ZipFile(fixtures / "escaped-text-limit.docx") as archive:
        document = archive.getinfo("custom/main.xml")
        if document.compress_size == 0 or document.file_size > document.compress_size * 1000:
            fail("escaped-text-limit.docx would be rejected by the ZIP ratio guard")
    if not (fixtures / "fixture.pdf").read_bytes().startswith(b"%PDF-"):
        fail("fixture.pdf has no PDF signature")


def validate_vendored_license() -> None:
    vendor = ROOT / "XMReader" / "Vendor" / "libmobi"
    if not (vendor / "COPYING").is_file() or not (vendor / "AUTHORS").is_file():
        fail("vendored libmobi license or author list is missing")
    if not (vendor / "AUTHORS").read_text().strip():
        fail("vendored libmobi author attribution is empty")

    expected_sources = {
        "buffer.c",
        "compression.c",
        "debug.c",
        "index.c",
        "memory.c",
        "meta.c",
        "opf.c",
        "parse_rawml.c",
        "read.c",
        "structure.c",
        "util.c",
        "xmlwriter.c",
    }
    actual_sources = {path.name for path in vendor.glob("*.c")}
    if actual_sources != expected_sources:
        fail(
            "vendored libmobi source set differs from the audited parser-only set: "
            f"missing={sorted(expected_sources - actual_sources)}, "
            f"unexpected={sorted(actual_sources - expected_sources)}"
        )

    root_license = (ROOT / "LICENSE").read_text()
    if "Third-party components" in root_license or "LGPL" in root_license:
        fail("root LICENSE must contain only XMReader's MIT license")
    for relative in (
        "LICENSES/BSD-2-Clause.txt",
        "LICENSES/LGPL-3.0-or-later.txt",
        "THIRD_PARTY_NOTICES.md",
    ):
        if not (ROOT / relative).is_file():
            fail(f"required license notice is missing: {relative}")


def main() -> None:
    validate_dependencies()
    validate_local_imports()
    validate_implementations()
    validate_artifacts()
    validate_vendored_license()
    print("PASS repository structure, fixtures, imports, dependency pins and licenses")


if __name__ == "__main__":
    main()
