#!/usr/bin/env python3
"""Regenerate deterministic binary fixtures used by XMReader's tests."""

from __future__ import annotations

import hashlib
import io
import pathlib
import struct
import zipfile


ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCES = ROOT / "Tests" / "FixtureSources"
OUTPUT = ROOT / "Tests" / "Fixtures"
FIXTURE_TIMESTAMP = (2024, 1, 1, 0, 0, 0)


def add_bytes(
    archive: zipfile.ZipFile,
    name: str,
    payload: bytes,
    compress_type: int = zipfile.ZIP_DEFLATED,
    *,
    is_directory: bool = False,
) -> None:
    info = zipfile.ZipInfo(name, FIXTURE_TIMESTAMP)
    info.compress_type = compress_type
    info.external_attr = (0o40755 if is_directory else 0o100644) << 16
    if is_directory:
        info.external_attr |= 0x10
    archive.writestr(info, payload)


def add_file(
    archive: zipfile.ZipFile,
    path: pathlib.Path,
    name: str,
    compress_type: int = zipfile.ZIP_DEFLATED,
) -> None:
    add_bytes(archive, name, path.read_bytes(), compress_type)


def add_tree(archive: zipfile.ZipFile, root: pathlib.Path) -> None:
    for path in sorted(root.rglob("*")):
        if path.is_file():
            add_file(archive, path, path.relative_to(root).as_posix())


def make_epub() -> None:
    target = OUTPUT / "fixture.epub"
    source = SOURCES / "EPUB"
    with zipfile.ZipFile(target, "w") as archive:
        add_file(archive, source / "mimetype", "mimetype", zipfile.ZIP_STORED)
        for path in sorted(source.rglob("*")):
            if path.is_file() and path.name != "mimetype":
                add_file(archive, path, path.relative_to(source).as_posix())


def make_docx() -> None:
    source = SOURCES / "DOCX"
    with zipfile.ZipFile(OUTPUT / "fixture.docx", "w", zipfile.ZIP_DEFLATED) as archive:
        add_tree(archive, source)

    relationship_path = pathlib.PurePosixPath("custom/_rels/main.xml.rels")
    with zipfile.ZipFile(
        OUTPUT / "oversized-relationship.docx", "w", zipfile.ZIP_DEFLATED
    ) as archive:
        for path in sorted(source.rglob("*")):
            if not path.is_file() or pathlib.PurePosixPath(
                path.relative_to(source).as_posix()
            ) == relationship_path:
                continue
            add_file(archive, path, path.relative_to(source).as_posix())
        target = "https://example.com/" + ("a" * 8192)
        relationship_xml = (
            '<?xml version="1.0" encoding="UTF-8"?>'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId5" '
            'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" '
            f'Target="{target}" TargetMode="External"/>'
            "</Relationships>"
        )
        add_bytes(archive, relationship_path.as_posix(), relationship_xml.encode())

    document_path = pathlib.PurePosixPath("custom/main.xml")
    with zipfile.ZipFile(
        OUTPUT / "escaped-text-limit.docx", "w", zipfile.ZIP_DEFLATED
    ) as archive:
        for path in sorted(source.rglob("*")):
            if not path.is_file() or pathlib.PurePosixPath(
                path.relative_to(source).as_posix()
            ) == document_path:
                continue
            add_file(archive, path, path.relative_to(source).as_posix())
        document_xml = (
            '<?xml version="1.0" encoding="UTF-8"?>'
            '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
            "<!--"
            + "".join(hashlib.sha256(str(index).encode()).hexdigest() for index in range(128))
            + "-->"
            "<w:body><w:p><w:r><w:t>"
            + ("'" * (7 * 1024 * 1024))
            + "</w:t></w:r></w:p></w:body></w:document>"
        )
        add_bytes(archive, document_path.as_posix(), document_xml.encode())

    with zipfile.ZipFile(
        OUTPUT / "oversized-anchor.docx", "w", zipfile.ZIP_DEFLATED
    ) as archive:
        for path in sorted(source.rglob("*")):
            if not path.is_file() or pathlib.PurePosixPath(
                path.relative_to(source).as_posix()
            ) == document_path:
                continue
            add_file(archive, path, path.relative_to(source).as_posix())
        anchor = "a" * 8193
        document_xml = (
            '<?xml version="1.0" encoding="UTF-8"?>'
            '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
            f'<w:body><w:p><w:hyperlink w:anchor="{anchor}">'
            "<w:r><w:t>link</w:t></w:r></w:hyperlink></w:p></w:body></w:document>"
        )
        add_bytes(archive, document_path.as_posix(), document_xml.encode())


def make_unsafe_zip() -> None:
    with zipfile.ZipFile(OUTPUT / "unsafe-path.zip", "w", zipfile.ZIP_DEFLATED) as archive:
        add_bytes(archive, "../escaped.txt", b"must never be written")


def make_directory_zip() -> None:
    with zipfile.ZipFile(OUTPUT / "directory-entry.zip", "w", zipfile.ZIP_DEFLATED) as archive:
        add_bytes(archive, "folder/", b"", zipfile.ZIP_STORED, is_directory=True)
        add_bytes(archive, "folder/reader.txt", b"directory entry works")


def single_entry_zip(payload: bytes) -> bytearray:
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as archive:
        add_bytes(archive, "payload.txt", payload)
    return bytearray(buffer.getvalue())


def make_corrupt_zips() -> None:
    bad_crc = single_entry_zip(b"CRC must be checked")
    local = bad_crc.index(b"PK\x03\x04")
    central = bad_crc.index(b"PK\x01\x02")
    wrong_crc = struct.unpack_from("<I", bad_crc, central + 16)[0] ^ 0xFFFFFFFF
    struct.pack_into("<I", bad_crc, local + 14, wrong_crc)
    struct.pack_into("<I", bad_crc, central + 16, wrong_crc)
    (OUTPUT / "bad-crc.zip").write_bytes(bad_crc)

    corrupt_deflate = single_entry_zip(b"deflate integrity " * 1024)
    local = corrupt_deflate.index(b"PK\x03\x04")
    name_length, extra_length = struct.unpack_from("<HH", corrupt_deflate, local + 26)
    data_offset = local + 30 + name_length + extra_length
    compressed_size = struct.unpack_from("<I", corrupt_deflate, local + 18)[0]
    corrupt_deflate[data_offset + compressed_size // 2] ^= 0xFF
    (OUTPUT / "corrupt-deflate.zip").write_bytes(corrupt_deflate)

    overdeclared = single_entry_zip(b"expanded output " * 1024)
    local = overdeclared.index(b"PK\x03\x04")
    central = overdeclared.index(b"PK\x01\x02")
    struct.pack_into("<I", overdeclared, local + 22, 1)
    struct.pack_into("<I", overdeclared, central + 24, 1)
    (OUTPUT / "overdeclared-output.zip").write_bytes(overdeclared)

    trailing = single_entry_zip(b"EOCD must end at EOF")
    trailing.extend(b"trailing bytes")
    (OUTPUT / "trailing-eocd.zip").write_bytes(trailing)


def make_minimal_pdf() -> None:
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R /Outlines 6 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 400] "
        b"/Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>",
        b"<< /Length 46 >>\nstream\nBT /F1 18 Tf 40 330 Td (XMReader PDF) Tj ET\nendstream",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        b"<< /Type /Outlines /First 7 0 R /Last 7 0 R /Count 1 >>",
        b"<< /Title (Start) /Parent 6 0 R /Dest [3 0 R /Fit] >>",
    ]
    output = io.BytesIO()
    output.write(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = [0]
    for index, payload in enumerate(objects, 1):
        offsets.append(output.tell())
        output.write(f"{index} 0 obj\n".encode())
        output.write(payload)
        output.write(b"\nendobj\n")
    xref = output.tell()
    output.write(f"xref\n0 {len(objects) + 1}\n".encode())
    output.write(b"0000000000 65535 f \n")
    for offset in offsets[1:]:
        output.write(f"{offset:010d} 00000 n \n".encode())
    output.write(
        f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\n"
        f"startxref\n{xref}\n%%EOF\n".encode()
    )
    (OUTPUT / "fixture.pdf").write_bytes(output.getvalue())


def main() -> None:
    OUTPUT.mkdir(parents=True, exist_ok=True)
    make_epub()
    make_docx()
    make_unsafe_zip()
    make_directory_zip()
    make_corrupt_zips()
    make_minimal_pdf()


if __name__ == "__main__":
    main()
