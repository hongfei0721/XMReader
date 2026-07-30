#import "XMTXTParser.h"
#import "XMBook+Internal.h"
#import "XMChapter+Internal.h"
#import "XMReaderUtilities.h"
#import <CoreFoundation/CoreFoundation.h>

static NSString *XMTXTDecode(NSData *data, NSString **encodingName) {
    const unsigned char *bytes = data.bytes;
    if (data.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
        if (encodingName) *encodingName = @"UTF-8";
        return [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(3, data.length - 3)]
                                    encoding:NSUTF8StringEncoding];
    }
    if (data.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
        if (encodingName) *encodingName = @"UTF-16LE";
        return [[NSString alloc] initWithData:data encoding:NSUTF16LittleEndianStringEncoding];
    }
    if (data.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
        if (encodingName) *encodingName = @"UTF-16BE";
        return [[NSString alloc] initWithData:data encoding:NSUTF16BigEndianStringEncoding];
    }

    NSString *automaticallyDecoded = nil;
    BOOL usedLossyConversion = NO;
    NSArray<NSNumber *> *suggestedEncodings = @[
        @(NSUTF8StringEncoding),
        @(CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000)),
        @(CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingBig5)),
        @(NSShiftJISStringEncoding),
        @(NSWindowsCP1252StringEncoding),
    ];
    NSStringEncoding detectedEncoding = [NSString
        stringEncodingForData:data
              encodingOptions:@{
                  NSStringEncodingDetectionSuggestedEncodingsKey: suggestedEncodings,
                  NSStringEncodingDetectionUseOnlySuggestedEncodingsKey: @YES,
                  NSStringEncodingDetectionAllowLossyKey: @NO
              }
              convertedString:&automaticallyDecoded
          usedLossyConversion:&usedLossyConversion];
    if (automaticallyDecoded && !usedLossyConversion) {
        if (encodingName) {
            CFStringEncoding CFEncoding =
                CFStringConvertNSStringEncodingToEncoding(detectedEncoding);
            *encodingName = [(__bridge NSString *)CFStringGetNameOfEncoding(CFEncoding) copy] ?:
                [NSString localizedNameOfStringEncoding:detectedEncoding];
        }
        return automaticallyDecoded;
    }

    NSArray<NSDictionary *> *candidates = @[
        @{@"name": @"UTF-8", @"value": @(NSUTF8StringEncoding)},
        @{@"name": @"GB18030",
          @"value": @(CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000))},
        @{@"name": @"Big5", @"value": @(CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingBig5))},
        @{@"name": @"Shift-JIS", @"value": @(NSShiftJISStringEncoding)},
        @{@"name": @"Windows-1252", @"value": @(NSWindowsCP1252StringEncoding)},
    ];
    for (NSDictionary *candidate in candidates) {
        NSString *decoded = [[NSString alloc] initWithData:data
                                                  encoding:[candidate[@"value"] unsignedIntegerValue]];
        if (decoded) {
            if (encodingName) *encodingName = candidate[@"name"];
            return decoded;
        }
    }
    return nil;
}

static NSString *XMTXTHTMLBody(NSString *content, NSString *title) {
    NSMutableString *body = [NSMutableString stringWithFormat:@"<h1>%@</h1>",
                             XMReaderHTMLStringByEscaping(title)];
    [content enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        if (line.length == 0) {
            [body appendString:@"<p>&nbsp;</p>"];
        } else {
            [body appendFormat:@"<p style=\"white-space:pre-wrap\">%@</p>",
             XMReaderHTMLStringByEscaping(line)];
        }
    }];
    return body;
}

@implementation XMTXTParser

- (XMDocumentFormat)format {
    return XMDocumentFormatTXT;
}

- (XMBook *)parseDocumentAtURL:(NSURL *)sourceURL
                    identifier:(NSString *)identifier
                workDirectoryURL:(NSURL *)workDirectoryURL
                       progress:(NSProgress *)progress
                          error:(NSError **)error {
    NSDictionary *attributes =
        [[NSFileManager defaultManager] attributesOfItemAtPath:sourceURL.path error:error];
    if (!attributes) return nil;
    if ([attributes fileSize] > 64 * 1024 * 1024) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit, @"TXT files larger than 64 MB are rejected.", nil);
        return nil;
    }
    NSData *data = [NSData dataWithContentsOfURL:sourceURL
                                         options:NSDataReadingMappedIfSafe
                                           error:error];
    if (!data) {
        return nil;
    }
    NSString *encodingName = nil;
    NSString *text = XMTXTDecode(data, &encodingName);
    if (!text) {
        if (error) {
            *error = XMReaderMakeError(XMReaderErrorInvalidDocument,
                                       @"The TXT character encoding could not be detected.", nil);
        }
        return nil;
    }
    text = [text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    text = [text stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    NSString *bookTitle = sourceURL.lastPathComponent.stringByDeletingPathExtension ?: @"Untitled";

    NSString *pattern =
        @"(?mi)^[\\t ]{0,4}(?:第[0-9０-９零〇一二三四五六七八九十百千万两]{1,16}"
         "(?:章|节|回|卷|部|篇)|chapter[\\t ]+[0-9ivxlcdm]+|序章|楔子|前言|后记)[^\\n]*";
    NSRegularExpression *expression = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                                 options:0
                                                                                   error:nil];
    NSArray<NSTextCheckingResult *> *matches =
        [expression matchesInString:text options:0 range:NSMakeRange(0, text.length)];
    NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
    NSMutableArray<NSString *> *titles = [NSMutableArray array];

    if (matches.count > 0) {
        if (matches.firstObject.range.location > 0) {
            NSRange prefaceRange = NSMakeRange(0, matches.firstObject.range.location);
            NSString *preface = [text substringWithRange:prefaceRange];
            if ([preface stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet].length > 0) {
                [ranges addObject:[NSValue valueWithRange:prefaceRange]];
                [titles addObject:@"正文"];
            }
        }
        [matches enumerateObjectsUsingBlock:^(NSTextCheckingResult *match, NSUInteger index, BOOL *stop) {
            NSUInteger end = index + 1 < matches.count ? matches[index + 1].range.location : text.length;
            NSUInteger start = NSMaxRange(match.range);
            while (start < end &&
                   [NSCharacterSet.newlineCharacterSet characterIsMember:[text characterAtIndex:start]]) {
                start += 1;
            }
            [ranges addObject:[NSValue valueWithRange:NSMakeRange(start, end - start)]];
            NSString *title = [[text substringWithRange:match.range]
                stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            [titles addObject:title.length > 0 ? title : [NSString stringWithFormat:@"第 %lu 章",
                                                          (unsigned long)index + 1]];
        }];
    } else {
        const NSUInteger targetLength = 60000;
        NSUInteger location = 0;
        while (location < text.length) {
            NSUInteger length = MIN(targetLength, text.length - location);
            NSRange safeRange = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(location, length)];
            if (safeRange.location < location) {
                NSUInteger delta = location - safeRange.location;
                safeRange.location = location;
                safeRange.length -= MIN(delta, safeRange.length);
            }
            [ranges addObject:[NSValue valueWithRange:safeRange]];
            [titles addObject:ranges.count == 1 ? bookTitle :
                [NSString stringWithFormat:@"第 %lu 部分", (unsigned long)ranges.count]];
            location = NSMaxRange(safeRange);
        }
    }

    NSURL *chapterDirectory = [workDirectoryURL URLByAppendingPathComponent:@"txt" isDirectory:YES];
    if (!XMReaderEnsureDirectory(chapterDirectory, error)) {
        return nil;
    }
    NSMutableArray<XMChapter *> *chapters = [NSMutableArray arrayWithCapacity:ranges.count];
    __block NSError *writeFailure = nil;
    [ranges enumerateObjectsUsingBlock:^(NSValue *value, NSUInteger index, BOOL *stop) {
        if (progress.cancelled) {
            *stop = YES;
            return;
        }
        NSRange range = value.rangeValue;
        NSString *chapterText = [text substringWithRange:range];
        NSString *chapterTitle = titles[index];
        NSURL *chapterURL = [chapterDirectory URLByAppendingPathComponent:
            [NSString stringWithFormat:@"chapter-%05lu.xhtml", (unsigned long)index]];
        NSError *writeError = nil;
        if (!XMReaderWriteHTML(XMTXTHTMLBody(chapterText, chapterTitle), chapterTitle, chapterURL, &writeError)) {
            writeFailure = writeError ?: XMReaderMakeError(
                XMReaderErrorFileUnavailable, @"A TXT chapter could not be written.", nil);
            *stop = YES;
            return;
        }
        XMChapter *chapter = [[XMChapter alloc]
            xm_initWithIdentifier:[NSString stringWithFormat:@"txt-%05lu", (unsigned long)index]
                            title:chapterTitle
                      contentKind:XMChapterContentKindHTML
                       contentURL:chapterURL
                     PDFPageIndex:0
          estimatedCharacterCount:chapterText.length
                     nestingLevel:0];
        [chapters addObject:chapter];
    }];
    if (writeFailure) {
        if (error) *error = writeFailure;
        return nil;
    }
    if (progress.cancelled) {
        if (error) *error = XMReaderMakeError(XMReaderErrorCancelled, @"TXT import was cancelled.", nil);
        return nil;
    }
    if (chapters.count == 0) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"The TXT document is empty.", nil);
        return nil;
    }
    return [[XMBook alloc] xm_initWithIdentifier:identifier
                                           title:bookTitle
                                         authors:@[]
                                          format:self.format
                                       sourceURL:sourceURL
                                        coverURL:nil
                                        chapters:chapters
                                        metadata:encodingName ? @{@"encoding": encodingName} : @{}
                                       pageCount:0];
}

@end
