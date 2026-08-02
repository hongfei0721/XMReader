#import <XCTest/XCTest.h>
#import "XMArchiveExtractor.h"
#import "XMBook.h"
#import "XMChapter.h"
#import "XMDOCXParser.h"
#import "XMEPUBParser.h"
#import "XMMOBIParser.h"
#import "XMPDFParser.h"
#import "XMReaderConfiguration.h"
#import "XMReaderUtilities.h"
#import "XMReaderTypes.h"
#import "XMTextLayout.h"
#import "XMTXTParser.h"
#import "XMXMLNode.h"
#include <math.h>

@interface XMParserTests : XCTestCase
@property (nonatomic, strong) NSURL *workDirectoryURL;
@end

@implementation XMParserTests

- (void)setUp {
    [super setUp];
    self.workDirectoryURL = [NSURL fileURLWithPath:
        [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]
                                       isDirectory:YES];
    XCTAssertTrue([[NSFileManager defaultManager] createDirectoryAtURL:self.workDirectoryURL
                                            withIntermediateDirectories:YES
                                                             attributes:nil
                                                                  error:nil]);
}

- (void)tearDown {
    [[NSFileManager defaultManager] removeItemAtURL:self.workDirectoryURL error:nil];
    [super tearDown];
}

- (NSURL *)fixture:(NSString *)name extension:(NSString *)extension {
    return [[NSBundle bundleForClass:self.class] URLForResource:name withExtension:extension];
}

- (NSProgress *)progress {
    return [NSProgress progressWithTotalUnitCount:INT64_MAX];
}

- (void)testTXTDetectsAllChaptersAndEscapesHTML {
    NSError *error = nil;
    XMBook *book = [[[XMTXTParser alloc] init]
        parseDocumentAtURL:[self fixture:@"chaptered-utf8" extension:@"txt"]
                identifier:@"txt-fixture"
            workDirectoryURL:self.workDirectoryURL
                   progress:self.progress
                      error:&error];
    XCTAssertNotNil(book);
    XCTAssertNil(error);
    NSArray<NSString *> *titles = [book.chapters valueForKey:@"title"];
    XCTAssertEqualObjects(
        titles, (@[@"前言", @"第一章 开始", @"第二章 继续", @"第三章 结尾"]));
    NSString *preface = [NSString stringWithContentsOfURL:book.chapters.firstObject.contentURL
                                                 encoding:NSUTF8StringEncoding
                                                    error:nil];
    XCTAssertTrue([preface containsString:@"&lt;必须转义&gt;"]);
    XCTAssertTrue([preface containsString:@"&amp; 保留"]);
}

- (void)testTXTRejectsExcessiveChapterHeadings {
    NSMutableString *text = [NSMutableString string];
    for (NSUInteger index = 0; index < 4097; index++) {
        [text appendFormat:@"第%lu章\n内容\n", (unsigned long)index + 1];
    }
    NSURL *sourceURL =
        [self.workDirectoryURL URLByAppendingPathComponent:@"too-many-headings.txt"];
    XCTAssertTrue([text writeToURL:sourceURL atomically:YES
                         encoding:NSUTF8StringEncoding error:nil]);
    NSError *error = nil;
    XMBook *book = [[[XMTXTParser alloc] init]
        parseDocumentAtURL:sourceURL
                identifier:@"txt-heading-limit"
            workDirectoryURL:self.workDirectoryURL
                   progress:self.progress
                      error:&error];
    XCTAssertNil(book);
    XCTAssertEqual(error.code, XMReaderErrorResourceLimit);
}

- (void)testBoundedCopyHashesExactBytesAndRemovesPartialOutput {
    NSData *sourceData = [@"abc" dataUsingEncoding:NSUTF8StringEncoding];
    NSURL *sourceURL = [self.workDirectoryURL URLByAppendingPathComponent:@"source.bin"];
    NSURL *destinationURL =
        [self.workDirectoryURL URLByAppendingPathComponent:@"copied/source.bin"];
    XCTAssertTrue([sourceData writeToURL:sourceURL options:NSDataWritingAtomic error:nil]);

    NSError *error = nil;
    NSString *digest = XMReaderCopyFileAndSHA256(
        sourceURL, destinationURL, sourceData.length, self.progress, &error);
    XCTAssertNil(error);
    XCTAssertEqualObjects(
        digest, @"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
    XCTAssertEqualObjects([NSData dataWithContentsOfURL:destinationURL], sourceData);

    NSURL *limitedDestinationURL =
        [self.workDirectoryURL URLByAppendingPathComponent:@"limited/source.bin"];
    error = nil;
    digest = XMReaderCopyFileAndSHA256(
        sourceURL, limitedDestinationURL, sourceData.length - 1, self.progress, &error);
    XCTAssertNil(digest);
    XCTAssertEqual(error.code, XMReaderErrorResourceLimit);
    XCTAssertFalse([[NSFileManager defaultManager]
        fileExistsAtPath:limitedDestinationURL.path]);
}

- (void)testConfigurationClampsUntrustedValues {
    XMReaderConfiguration *configuration = XMReaderConfiguration.defaultConfiguration;
    configuration.fontSize = NAN;
    XCTAssertEqualWithAccuracy(configuration.fontSize, 18.0, 0.001);
    configuration.fontSize = -100;
    XCTAssertEqualWithAccuracy(configuration.fontSize, 8.0, 0.001);
    configuration.lineHeightMultiple = INFINITY;
    XCTAssertEqualWithAccuracy(configuration.lineHeightMultiple, 1.45, 0.001);
    configuration.contentInsets = UIEdgeInsetsMake(NAN, -1, 900, INFINITY);
    XCTAssertEqualWithAccuracy(configuration.contentInsets.top, 0, 0.001);
    XCTAssertEqualWithAccuracy(configuration.contentInsets.left, 0, 0.001);
    XCTAssertEqualWithAccuracy(configuration.contentInsets.bottom, 512, 0.001);
    XCTAssertEqualWithAccuracy(configuration.contentInsets.right, 0, 0.001);
    configuration.theme = (XMReaderTheme)-1;
    XCTAssertEqual(configuration.theme, XMReaderThemePaper);
}

- (void)testEPUBUsesSpineOrderAndNavigationTitles {
    NSError *error = nil;
    XMBook *book = [[[XMEPUBParser alloc] init]
        parseDocumentAtURL:[self fixture:@"fixture" extension:@"epub"]
                identifier:@"epub-fixture"
            workDirectoryURL:self.workDirectoryURL
                   progress:self.progress
                      error:&error];
    XCTAssertNotNil(book);
    XCTAssertNil(error);
    XCTAssertEqualObjects(book.title, @"XMReader EPUB Fixture");
    XCTAssertEqual(book.chapters.count, 2);
    XCTAssertEqualObjects(book.chapters[0].title, @"第一章 开始");
    XCTAssertEqualObjects(book.chapters[1].title, @"第二章 继续");
}

- (void)testDOCXConvertsHeadingsRunsAndLinks {
    NSError *error = nil;
    XMBook *book = [[[XMDOCXParser alloc] init]
        parseDocumentAtURL:[self fixture:@"fixture" extension:@"docx"]
                identifier:@"docx-fixture"
            workDirectoryURL:self.workDirectoryURL
                   progress:self.progress
                      error:&error];
    XCTAssertNotNil(book);
    XCTAssertNil(error);
    XCTAssertEqualObjects(book.title, @"XMReader DOCX Fixture");
    XCTAssertEqual(book.chapters.count, 2);
    NSString *firstChapter = [NSString stringWithContentsOfURL:book.chapters.firstObject.contentURL
                                                      encoding:NSUTF8StringEncoding
                                                         error:nil];
    XCTAssertTrue([firstChapter containsString:@"<strong>粗体</strong>"]);
    XCTAssertTrue([firstChapter containsString:@"https://example.com/"]);
    NSString *lastChapter = [NSString stringWithContentsOfURL:book.chapters.lastObject.contentURL
                                                     encoding:NSUTF8StringEncoding
                                                        error:nil];
    XCTAssertFalse([lastChapter containsString:@"删除内容"]);
}

- (void)testDOCXRejectsOversizedRelationshipTargets {
    NSError *error = nil;
    XMBook *book = [[[XMDOCXParser alloc] init]
        parseDocumentAtURL:[self fixture:@"oversized-relationship" extension:@"docx"]
                identifier:@"docx-relationship-limit"
            workDirectoryURL:self.workDirectoryURL
                   progress:self.progress
                      error:&error];
    XCTAssertNil(book);
    XCTAssertEqual(error.code, XMReaderErrorResourceLimit);
}

- (void)testDOCXRejectsEscapedTextAmplification {
    NSError *error = nil;
    XMBook *book = [[[XMDOCXParser alloc] init]
        parseDocumentAtURL:[self fixture:@"escaped-text-limit" extension:@"docx"]
                identifier:@"docx-escaped-text-limit"
            workDirectoryURL:self.workDirectoryURL
                   progress:self.progress
                      error:&error];
    XCTAssertNil(book);
    XCTAssertEqual(error.code, XMReaderErrorResourceLimit);
}

- (void)testDOCXRejectsOversizedLocalAnchors {
    NSError *error = nil;
    XMBook *book = [[[XMDOCXParser alloc] init]
        parseDocumentAtURL:[self fixture:@"oversized-anchor" extension:@"docx"]
                identifier:@"docx-anchor-limit"
            workDirectoryURL:self.workDirectoryURL
                   progress:self.progress
                      error:&error];
    XCTAssertNil(book);
    XCTAssertEqual(error.code, XMReaderErrorResourceLimit);
}

- (void)testPDFPreservesFixedLayout {
    NSError *error = nil;
    XMBook *book = [[[XMPDFParser alloc] init]
        parseDocumentAtURL:[self fixture:@"fixture" extension:@"pdf"]
                identifier:@"pdf-fixture"
            workDirectoryURL:self.workDirectoryURL
                   progress:self.progress
                      error:&error];
    XCTAssertNotNil(book);
    XCTAssertNil(error);
    XCTAssertEqual(book.pageCount, 1);
    XCTAssertEqual(book.chapters.firstObject.contentKind, XMChapterContentKindPDFPage);
}

- (void)testMOBIReconstructsHUFFCDICKF8 {
    NSError *error = nil;
    XMBook *book = [[[XMMOBIParser alloc] init]
        parseDocumentAtURL:[self fixture:@"sample-unicode-huffdic" extension:@"mobi"]
                identifier:@"mobi-fixture"
            workDirectoryURL:self.workDirectoryURL
                   progress:self.progress
                      error:&error];
    XCTAssertNotNil(book);
    XCTAssertNil(error);
    XCTAssertGreaterThan(book.chapters.count, 0);
    XCTAssertEqualObjects(book.metadata[@"kindleFormat"], @"KF8");
    XCTAssertTrue([[NSFileManager defaultManager]
        fileExistsAtPath:book.chapters.firstObject.contentURL.path]);
}

- (void)testMOBIRejectsDRM {
    NSError *error = nil;
    XMBook *book = [[[XMMOBIParser alloc] init]
        parseDocumentAtURL:[self fixture:@"sample-drm-v1" extension:@"mobi"]
                identifier:@"drm-fixture"
            workDirectoryURL:self.workDirectoryURL
                   progress:self.progress
                      error:&error];
    XCTAssertNil(book);
    XCTAssertEqual(error.code, XMReaderErrorEncryptedDocument);
}

- (void)testMOBIRejectsExcessiveFDSTSectionCountBeforeReconstruction {
    NSMutableData *data =
        [[NSData dataWithContentsOfURL:[self fixture:@"sample-unicode-huffdic" extension:@"mobi"]]
            mutableCopy];
    XCTAssertGreaterThan(data.length, (NSUInteger)82);
    if (data.length <= 82) return;
    const unsigned char *bytes = data.bytes;
    uint16_t recordCount = ((uint16_t)bytes[76] << 8) | bytes[77];
    XCTAssertLessThanOrEqual((NSUInteger)recordCount, (data.length - 78) / 8);
    if ((NSUInteger)recordCount > (data.length - 78) / 8) return;
    NSUInteger selectedRecordZeroOffset = NSNotFound;
    for (NSUInteger index = 0; index < recordCount; index++) {
        NSUInteger tableOffset = 78 + (index * 8);
        uint32_t recordOffset = ((uint32_t)bytes[tableOffset] << 24) |
            ((uint32_t)bytes[tableOffset + 1] << 16) |
            ((uint32_t)bytes[tableOffset + 2] << 8) |
            bytes[tableOffset + 3];
        if ((NSUInteger)recordOffset > data.length ||
            data.length - (NSUInteger)recordOffset < 40) {
            continue;
        }
        BOOL hasMOBIHeader = bytes[recordOffset + 16] == 'M' &&
            bytes[recordOffset + 17] == 'O' &&
            bytes[recordOffset + 18] == 'B' &&
            bytes[recordOffset + 19] == 'I';
        uint32_t version = ((uint32_t)bytes[recordOffset + 36] << 24) |
            ((uint32_t)bytes[recordOffset + 37] << 16) |
            ((uint32_t)bytes[recordOffset + 38] << 8) |
            bytes[recordOffset + 39];
        if (hasMOBIHeader && version >= 8) {
            selectedRecordZeroOffset = recordOffset;
            break;
        }
    }
    XCTAssertNotEqual(selectedRecordZeroOffset, NSNotFound);
    if (selectedRecordZeroOffset == NSNotFound) return;
    NSUInteger sectionCountOffset = selectedRecordZeroOffset + 196;
    XCTAssertLessThanOrEqual(sectionCountOffset + 4, data.length);
    if (sectionCountOffset > data.length || data.length - sectionCountOffset < 4) return;
    const unsigned char excessiveSectionCount[] = {0x00, 0x00, 0x10, 0x01};
    [data replaceBytesInRange:NSMakeRange(sectionCountOffset, 4)
                   withBytes:excessiveSectionCount];
    NSURL *maliciousURL = [self.workDirectoryURL URLByAppendingPathComponent:@"fdst-bomb.azw3"];
    XCTAssertTrue([data writeToURL:maliciousURL options:NSDataWritingAtomic error:nil]);

    NSError *error = nil;
    XMBook *book = [[[XMMOBIParser alloc] init]
        parseDocumentAtURL:maliciousURL
                identifier:@"mobi-fdst-limit"
            workDirectoryURL:self.workDirectoryURL
                   progress:self.progress
                      error:&error];
    XCTAssertNil(book);
    XCTAssertEqual(error.code, XMReaderErrorResourceLimit);
}

- (void)testMOBIRejectsExcessiveIndexEntryCountBeforeReconstruction {
    NSMutableData *data =
        [[NSData dataWithContentsOfURL:[self fixture:@"sample-ncx" extension:@"mobi"]]
            mutableCopy];
    XCTAssertGreaterThan(data.length, (NSUInteger)(78 + (8 * 14) + 4));
    if (data.length <= 78 + (8 * 14) + 4) return;
    const unsigned char *bytes = data.bytes;
    NSUInteger recordTableOffset = 78 + (8 * 14);
    uint32_t indexRecordOffset = ((uint32_t)bytes[recordTableOffset] << 24) |
        ((uint32_t)bytes[recordTableOffset + 1] << 16) |
        ((uint32_t)bytes[recordTableOffset + 2] << 8) |
        bytes[recordTableOffset + 3];
    NSUInteger entryCountOffset = (NSUInteger)indexRecordOffset + 36;
    XCTAssertLessThanOrEqual(entryCountOffset + 4, data.length);
    if (entryCountOffset > data.length || data.length - entryCountOffset < 4) return;
    const unsigned char excessiveEntryCount[] = {0x00, 0x03, 0x0D, 0x41};
    [data replaceBytesInRange:NSMakeRange(entryCountOffset, 4)
                   withBytes:excessiveEntryCount];
    NSURL *maliciousURL = [self.workDirectoryURL URLByAppendingPathComponent:@"index-bomb.azw3"];
    XCTAssertTrue([data writeToURL:maliciousURL options:NSDataWritingAtomic error:nil]);

    NSError *error = nil;
    XMBook *book = [[[XMMOBIParser alloc] init]
        parseDocumentAtURL:maliciousURL
                identifier:@"mobi-index-limit"
            workDirectoryURL:self.workDirectoryURL
                   progress:self.progress
                      error:&error];
    XCTAssertNil(book);
    XCTAssertEqual(error.code, XMReaderErrorResourceLimit);
}

- (void)testArchiveRejectsParentTraversal {
    NSError *error = nil;
    NSURL *outputURL = [self.workDirectoryURL URLByAppendingPathComponent:@"unsafe" isDirectory:YES];
    BOOL success = [XMArchiveExtractor extractArchiveAtURL:[self fixture:@"unsafe-path" extension:@"zip"]
                                            toDirectoryURL:outputURL
                                                    limits:XMArchiveLimits.defaultLimits
                                                  progress:self.progress
                                                     error:&error];
    XCTAssertFalse(success);
    XCTAssertEqual(error.code, XMReaderErrorUnsafeArchive);
    XCTAssertFalse([[NSFileManager defaultManager]
        fileExistsAtPath:[self.workDirectoryURL.URLByDeletingLastPathComponent
                              URLByAppendingPathComponent:@"escaped.txt"].path]);
}

- (void)testArchiveExtractsExplicitDirectoryEntries {
    NSError *error = nil;
    NSURL *outputURL = [self.workDirectoryURL URLByAppendingPathComponent:@"directory" isDirectory:YES];
    BOOL success = [XMArchiveExtractor
        extractArchiveAtURL:[self fixture:@"directory-entry" extension:@"zip"]
             toDirectoryURL:outputURL
                     limits:XMArchiveLimits.defaultLimits
                   progress:self.progress
                      error:&error];
    XCTAssertTrue(success);
    XCTAssertNil(error);
    XCTAssertTrue([[NSFileManager defaultManager]
        fileExistsAtPath:[outputURL URLByAppendingPathComponent:@"folder/reader.txt"].path]);
}

- (void)testArchiveRejectsCorruptStreamsAndMetadata {
    NSArray<NSDictionary *> *fixtures = @[
        @{@"name": @"bad-crc", @"code": @(XMReaderErrorInvalidArchive)},
        @{@"name": @"corrupt-deflate", @"code": @(XMReaderErrorInvalidArchive)},
        @{@"name": @"overdeclared-output", @"code": @(XMReaderErrorResourceLimit)},
        @{@"name": @"trailing-eocd", @"code": @(XMReaderErrorInvalidArchive)}
    ];
    for (NSDictionary *fixture in fixtures) {
        NSError *error = nil;
        NSURL *outputURL = [self.workDirectoryURL URLByAppendingPathComponent:fixture[@"name"]
                                                                  isDirectory:YES];
        BOOL success = [XMArchiveExtractor
            extractArchiveAtURL:[self fixture:fixture[@"name"] extension:@"zip"]
                 toDirectoryURL:outputURL
                         limits:XMArchiveLimits.defaultLimits
                       progress:self.progress
                          error:&error];
        XCTAssertFalse(success, @"Fixture should fail: %@", fixture[@"name"]);
        XCTAssertEqual(error.code, [fixture[@"code"] integerValue],
                       @"Unexpected error for %@", fixture[@"name"]);
    }
}

- (void)testXMLRejectsDTDDeclarations {
    NSData *data = [@"<?xml version=\"1.0\"?><!DOCTYPE doc [<!ENTITY x \"boom\">]><doc>&x;</doc>"
        dataUsingEncoding:NSUTF8StringEncoding];
    NSError *error = nil;
    XCTAssertNil([XMXMLDocument documentWithData:data error:&error]);
    XCTAssertEqual(error.code, XMReaderErrorInvalidDocument);
}

- (void)testHTMLSanitizerRemovesActiveAndEscapingContent {
    NSURL *chapterURL = [self.workDirectoryURL URLByAppendingPathComponent:@"unsafe.xhtml"];
    NSURL *vectorURL = [self.workDirectoryURL URLByAppendingPathComponent:@"unsafe.svg"];
    XCTAssertTrue([@"<svg xmlns=\"http://www.w3.org/2000/svg\"><script/></svg>"
        writeToURL:vectorURL atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    NSString *HTML =
        @"<html><body><script>alert(1)</script>"
         "<img src=\"file:///etc/passwd\" srcset=\"file:///etc/passwd 1x\" onerror=\"alert(2)\">"
         "<img src=\"unsafe.svg\">"
         "<a href=\"javascript:alert(3)\" onclick=\"alert(4)\">link</a>"
         "<p style=\"background:url(file:///etc/passwd)\">safe text</p></body></html>";
    XCTAssertTrue([HTML writeToURL:chapterURL atomically:YES
                          encoding:NSUTF8StringEncoding error:nil]);
    NSError *error = nil;
    XCTAssertTrue(XMReaderSanitizeHTMLAtURL(chapterURL, self.workDirectoryURL, &error));
    XCTAssertNil(error);
    NSString *sanitized = [NSString stringWithContentsOfURL:chapterURL
                                                   encoding:NSUTF8StringEncoding error:nil];
    XCTAssertTrue([sanitized containsString:@"safe text"]);
    XCTAssertFalse([sanitized.lowercaseString containsString:@"<script"]);
    XCTAssertFalse([sanitized.lowercaseString containsString:@"onerror"]);
    XCTAssertFalse([sanitized.lowercaseString containsString:@"onclick"]);
    XCTAssertFalse([sanitized.lowercaseString containsString:@"srcset"]);
    XCTAssertFalse([sanitized.lowercaseString containsString:@"javascript:"]);
    XCTAssertFalse([sanitized containsString:@"file:///etc/passwd"]);
    XCTAssertFalse([sanitized containsString:@"unsafe.svg"]);
}

- (void)testHTMLSanitizerRejectsStylesheetAmplification {
    NSURL *stylesheetURL = [self.workDirectoryURL URLByAppendingPathComponent:@"style.css"];
    XCTAssertTrue([@"body{color:#333}" writeToURL:stylesheetURL atomically:YES
                                         encoding:NSUTF8StringEncoding error:nil]);
    NSMutableString *HTML = [NSMutableString stringWithString:@"<html><head>"];
    for (NSUInteger index = 0; index < 129; index++) {
        [HTML appendString:@"<link rel=\"stylesheet\" href=\"style.css\">"];
    }
    [HTML appendString:@"</head><body>text</body></html>"];
    NSURL *chapterURL = [self.workDirectoryURL URLByAppendingPathComponent:@"amplification.xhtml"];
    XCTAssertTrue([HTML writeToURL:chapterURL atomically:YES
                          encoding:NSUTF8StringEncoding error:nil]);
    NSError *error = nil;
    XCTAssertFalse(XMReaderSanitizeHTMLAtURL(chapterURL, self.workDirectoryURL, &error));
    XCTAssertEqual(error.code, XMReaderErrorResourceLimit);
}

- (void)testPaginationRangesAreContinuousAndComplete {
    NSError *error = nil;
    XMBook *book = [[[XMEPUBParser alloc] init]
        parseDocumentAtURL:[self fixture:@"fixture" extension:@"epub"]
                identifier:@"pagination-fixture"
            workDirectoryURL:self.workDirectoryURL
                   progress:self.progress
                      error:&error];
    XMTextLayout *layout = [XMTextLayout layoutForChapter:book.chapters.firstObject
                                                 pageSize:CGSizeMake(280, 360)
                                            configuration:XMReaderConfiguration.defaultConfiguration
                                                    error:&error];
    XCTAssertNotNil(layout);
    NSUInteger location = 0;
    for (NSValue *value in layout.pageRanges) {
        NSRange range = value.rangeValue;
        XCTAssertEqual(range.location, location);
        XCTAssertGreaterThan(range.length, 0);
        location = NSMaxRange(range);
    }
    XCTAssertEqual(location, layout.attributedString.length);
}

@end
