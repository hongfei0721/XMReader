# XMReader

简体中文 | [English](README.md)

[![CocoaPods](https://img.shields.io/cocoapods/v/XMReader.svg?style=flat)](https://cocoapods.org/pods/XMReader)
[![Platform](https://img.shields.io/badge/platform-iOS%2014%2B-4c8bf5.svg)](https://github.com/hongfei0721/XMReader)
[![CI](https://github.com/hongfei0721/XMReader/actions/workflows/ci.yml/badge.svg)](https://github.com/hongfei0721/XMReader/actions/workflows/ci.yml)
[![License](https://img.shields.io/badge/Core-MIT-blue.svg)](LICENSE)

<p align="center">
  <img src="docs/assets/demo.gif" width="360" alt="XMReader 目录、分页与主题切换演示">
</p>

XMReader 是一个面向 iOS 14+ 的 Objective-C 阅读器组件，支持：

- EPUB 2/3
- TXT（UTF-8、UTF-16、GB18030、Big5、Shift-JIS、Windows-1252）
- DOCX
- PDF
- 可选的无 DRM MOBI/MOBI7 与 KF8/AZW3

可重排格式统一转换为章节 HTML，使用 DTCoreText 1.6.28 排版和分页；PDF
保留固定版式，使用 PDFKit 显示。整体借鉴 XDSReader 的“书籍—章节—阅读会话”
职责拆分，但代码为 clean-room 重写，没有复制 XDSReader 源码或资源。

## 功能

- 按 EPUB spine 保证阅读顺序，支持 EPUB 2 NCX 与 EPUB 3 nav 标题
- TXT 编码识别、中英文标题切章、无标题长文分块
- DOCX OOXML 文本、标题、粗体/斜体/下划线/删除线、上下标、换行、图片关系与链接转换
- MOBI PalmDOC、无压缩、HUFF/CDIC、hybrid KF7/KF8、资源与 NCX 重建
- DTCoreText 连续 `NSRange` 分页，旋转和字号变化后以 UTF-16 字符位置恢复
- PDFKit 横向单页翻页与 PDF outline 目录
- 字号、纸张/护眼/夜间主题、目录、进度与自动恢复
- ZIP Slip 路径校验，以及条目数、单项大小和总解压大小限制
- HTML/CSS 输出、XML 结构、DOCX 章节数与 MOBI 重建内存预算
- SHA-256 内容指纹缓存，同一本书重复打开不再重复解析

## 安装

```ruby
platform :ios, '14.0'

target 'YourApp' do
  use_frameworks!
  pod 'XMReader', '~> 0.1.0'
end
```

项目固定使用 Objective-C 版本的：

- `DTCoreText 1.6.28`
- `DTFoundation 1.7.19`

当前 DTCoreText 2.x 已迁移到 Swift，不适合本项目的纯 Objective-C 目标。

默认安装只包含 MIT/BSD 许可链路的 Core，支持 EPUB、TXT、DOCX 和 PDF。
如需无 DRM 的 MOBI/AZW3，请明确选择 LGPL 组件：

```ruby
pod 'XMReader/MOBI', '~> 0.1.0'
```

`XMReader/MOBI` 会静态编译 vendored libmobi。分发应用前请阅读
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 并评估 LGPL 合规要求。

## 使用

```objective-c
#import <XMReader/XMReader.h>

NSURL *fileURL = /* 本地 epub/txt/docx/pdf/mobi/azw3 URL */;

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

`openDocumentAtURL:completion:` 返回 `NSProgress`，可以直接取消耗时导入：

```objective-c
NSProgress *progress = [[XMReaderService sharedService]
    openDocumentAtURL:fileURL completion:^(XMBook *book, NSError *error) {
        // ...
    }];
[progress cancel];
```

## 架构

```text
XMReaderService
  ├─ XMEPUBParser ─┐
  ├─ XMTXTParser   │
  ├─ XMDOCXParser ├─> XMBook / XMChapter ─> DTCoreText ─> XMTextLayout
  ├─ XMMOBIParser ┘                                └─> UIPageViewController
  └─ XMPDFParser ─────> PDFDocument ──────────────────> PDFView
```

阅读位置保存的是章节和 UTF-16 字符偏移，而不是不稳定的页码。字号、页面尺寸或
方向改变后，XMReader 会重新分页并定位到包含该字符的页面。

## 格式边界

| 格式 | 当前支持 | 明确不支持 |
|---|---|---|
| EPUB | EPUB 2/3 reflowable、spine、NCX/nav、CSS、图片 | DRM、fixed-layout 视觉等价、远程资源 |
| TXT | 多编码、自动切章、长文分块 | 编码无法无损识别的文件 |
| DOCX | 常见正文/标题/run 样式/链接/图片、表格内容扁平化 | 宏、OLE 对象、图表/SmartArt、公式精确版式、加密 DOCX |
| PDF | 原始页面、outline、横向翻页 | 密码保护 PDF、把 PDF 强制重排为小说文本 |
| MOBI/AZW3 | DRM-free MOBI7、PalmDOC、HUFF/CDIC、KF8/AZW3 | DRM、KFX、Topaz、AZW4 Print Replica、固定版式 Kindle 视觉等价 |

DOCX 转换目标是“适合连续阅读的语义正文”，不是 Word 像素级排版复刻。PDF 则做
相反选择：完整保留页面版式，不把抽取文本错误地包装成小说页面。

## Demo

```bash
cd Example
pod install
open XMReaderDemo.xcworkspace
```

Demo 提供系统文件选择器，可直接导入六类格式。

## 测试

```bash
# macOS + Xcode：lint podspec，并构建/运行 Tests test_spec
pod lib lint XMReader.podspec --no-subspecs --test-specs=Tests

# 不包含 LGPL libmobi 的 Core-only 集成检查
pod lib lint XMReader.podspec --subspec=Core --skip-tests

# 构建 Demo
pod install --project-directory=Example
xcodebuild build \
  -workspace Example/XMReaderDemo.xcworkspace \
  -scheme XMReaderDemo \
  -sdk iphonesimulator \
  CODE_SIGNING_ALLOWED=NO

# 任何带 C99 编译器的环境：验证夹具和 vendored libmobi
./scripts/validate.sh
```

测试夹具覆盖 EPUB spine/nav、TXT 首尾章节与 HTML 转义、DOCX 根关系/heading/run/link、
PDF outline、MOBI 无压缩/HUFF-CDIC/KF8、DRM 拒绝，以及 ZIP 目录项、父目录穿越、
CRC、损坏 deflate、声明大小和 EOCD 边界。

## 许可证

XMReader 自有代码为 MIT。DTCoreText 和 DTFoundation 为 BSD 2-Clause。
`XMReader/MOBI` 是非默认的可选 subspec，随附的 libmobi 为 LGPL-3.0-or-later；分发包含该 subspec
的应用时，需要满足 LGPL 的 notice、源码、重新链接和逆向工程条款。具体版本和
完整说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

## 参与贡献

欢迎提交 Issue 和 Pull Request。当前方向见 [ROADMAP.md](ROADMAP.md)，版本变化见 [CHANGELOG.md](CHANGELOG.md)，开发流程与验证命令见 [CONTRIBUTING.md](CONTRIBUTING.md)。
