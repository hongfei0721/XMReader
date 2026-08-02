# Third-party notices

The root [LICENSE](LICENSE) applies only to XMReader's original source.
Third-party components retain their own licenses and copyright notices.

## DTCoreText 1.6.28

Copyright (c) Cocoanetics. XMReader consumes DTCoreText as a CocoaPods
dependency and does not vendor its source. It is distributed under the BSD
2-Clause License. See <https://github.com/Cocoanetics/DTCoreText/tree/1.6.28>
and [LICENSES/BSD-2-Clause.txt](LICENSES/BSD-2-Clause.txt).

## DTFoundation 1.7.19

Copyright (c) Cocoanetics. XMReader consumes DTFoundation as a CocoaPods
dependency and does not vendor its source. It is distributed under the BSD
2-Clause License. See
<https://github.com/Cocoanetics/DTFoundation/tree/1.7.19> and
[LICENSES/BSD-2-Clause.txt](LICENSES/BSD-2-Clause.txt).

## libmobi

Copyright (c) 2014-2024 Bartek Fabiszewski and contributors. The source under
`XMReader/Vendor/libmobi` is from upstream commit
`906274205c11944b628da1c553b255acb1af7c55` and remains licensed under the
GNU Lesser General Public License, version 3 or later. The complete license is
available at [LICENSES/LGPL-3.0-or-later.txt](LICENSES/LGPL-3.0-or-later.txt)
and beside the vendored source as `COPYING`; primary-author attribution is
preserved in `AUTHORS`, and per-file copyright notices remain intact.

The vendored directory is intentionally limited to the parser sources and
headers required by the `XMReader/MOBI` subspec. DRM decryption, MOBI writing,
random-number, SHA-1, and unused miniz implementations are not distributed.
XMReader detects and rejects encrypted documents.

The four `Tests/Fixtures/sample-*.mobi` files are copied from the same
libmobi commit's `tests/samples` directory and are retained solely as parser
regression fixtures under LGPL-3.0-or-later.

MOBI support is an explicit opt-in and is not included by the default
`XMReader` installation. Applications that distribute `XMReader/MOBI`
must independently satisfy the LGPL's notice, source, relinking, and
reverse-engineering requirements. Seek legal review before using this subspec
in a closed-source App Store distribution.

## XDSReader

XDSReader by xudusheng inspired the high-level book/chapter/session separation
and page-turning interaction. Its repository has no open-source license, so no
XDSReader source code or assets are copied into this project. XMReader is an
independent clean-room implementation.
