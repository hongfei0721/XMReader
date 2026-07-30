# Third-party notices

XMReader's own Objective-C source is licensed under the MIT License.

## DTCoreText 1.6.28

Copyright (c) Cocoanetics. DTCoreText is distributed under the BSD 2-Clause
License. XMReader consumes it as a CocoaPods dependency and does not vendor its
source. See <https://github.com/Cocoanetics/DTCoreText/tree/1.6.28>.

## DTFoundation 1.7.19

Copyright (c) Cocoanetics. DTFoundation is distributed under the BSD 2-Clause
License. XMReader consumes it as a CocoaPods dependency and does not vendor its
source. See <https://github.com/Cocoanetics/DTFoundation/tree/1.7.19>.

The following BSD 2-Clause text applies to both pinned Cocoanetics projects:

> Copyright (c) 2011, Oliver Drobnik All rights reserved.
>
> Redistribution and use in source and binary forms, with or without
> modification, are permitted provided that the following conditions are met:
>
> - Redistributions of source code must retain the above copyright notice,
>   this list of conditions and the following disclaimer.
>
> - Redistributions in binary form must reproduce the above copyright notice,
>   this list of conditions and the following disclaimer in the documentation
>   and/or other materials provided with the distribution.
>
> THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
> AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
> IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
> ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE
> LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
> CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
> SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
> INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
> CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
> ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
> POSSIBILITY OF SUCH DAMAGE.

## libmobi

Copyright (c) 2014-2024 Bartek Fabiszewski and contributors. The source under
`XMReader/Vendor/libmobi` is from commit
`906274205c11944b628da1c553b255acb1af7c55` and is licensed under the GNU
Lesser General Public License, version 3 or later. The complete license and
primary-author attribution are included beside the source as `COPYING` and
`AUTHORS`; per-file copyright notices are retained in the vendored source.

The four `Tests/Fixtures/sample-*.mobi` files are copied from the same libmobi
commit's `tests/samples` directory and are retained solely as parser regression
fixtures under the repository's LGPL-3.0-or-later terms.

The `XMReader/MOBI` CocoaPods subspec compiles this code. Applications that
distribute that subspec must independently satisfy the LGPL's relinking,
notice, source-offer, and reverse-engineering requirements. Use
`XMReader/Core` when MOBI/AZW3 support is not required. Seek legal review for a
closed-source App Store distribution.

## XDSReader

XDSReader by xudusheng inspired the high-level book/chapter/session separation
and page-turning interaction. Its repository has no open-source license, so no
XDSReader source code or assets are copied into this project. XMReader is an
independent clean-room implementation.
