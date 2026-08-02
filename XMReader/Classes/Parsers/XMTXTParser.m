#import "XMTXTParser.h"
#import "XMBook+Internal.h"
#import "XMChapter+Internal.h"
#import "XMReaderUtilities.h"
#import <CoreFoundation/CoreFoundation.h>

static const NSUInteger XMTXTMaximumDecodedCharacters = 16 * 1024 * 1024;
static const NSUInteger XMTXTMaximumChapterCount = 4096;
static const NSUInteger XMTXTTargetChapterCharacters = 60000;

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
    if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular]) {
        if (error && attributes) {
            *error = XMReaderMakeError(
                XMReaderErrorFileUnavailable, @"The TXT source is not a regular file.", nil);
        }
        return nil;
    }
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
    if (text.length > XMTXTMaximumDecodedCharacters) {
        if (error) {
            *error = XMReaderMakeError(
                XMReaderErrorResourceLimit,
                @"The decoded TXT text exceeds the 16-million-character safety limit.", nil);
        }
        return nil;
    }
    text = [text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    text = [text stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    NSString *bookTitle = XMReaderLimitedString(
        sourceURL.lastPathComponent.stringByDeletingPathExtension ?: @"Untitled", 1024);

    // Requiring whitespace before an optional title prevents short prose such
    // as “第一章正文” from being mistaken for another chapter heading.
    NSString *pattern =
        @"(?mi)^[\\t ]{0,4}(?:"
         "第[0-9０-９零〇一二三四五六七八九十百千万两]{1,16}(?:章|节|回|卷|部|篇)"
             "(?:[\\t 　]+[^\\n]*)?"
         "|chapter[\\t ]+[0-9ivxlcdm]+(?:[\\t ]+[^\\n]*)?"
         "|(?:序章|楔子|前言|后记)(?:[\\t 　]+[^\\n]*)?"
         ")[\\t ]*$";
    NSRegularExpression *expression = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                                 options:0
                                                                                   error:nil];
    NSMutableArray<NSTextCheckingResult *> *matches = [NSMutableArray array];
    __block BOOL tooManyHeadings = NO;
    [expression enumerateMatchesInString:text
                                 options:0
                                   range:NSMakeRange(0, text.length)
                              usingBlock:^(NSTextCheckingResult *result,
                                           NSMatchingFlags flags,
                                           BOOL *stop) {
        if (!result) return;
        if (matches.count >= XMTXTMaximumChapterCount) {
            tooManyHeadings = YES;
            *stop = YES;
            return;
        }
        [matches addObject:result];
    }];
    if (tooManyHeadings) {
        if (error) {
            *error = XMReaderMakeError(
                XMReaderErrorResourceLimit, @"The TXT document contains too many chapter headings.", nil);
        }
        return nil;
    }
    NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    __block NSError *splitFailure = nil;
    void (^appendSegment)(NSRange, NSString *) = ^(NSRange segmentRange, NSString *segmentTitle) {
        if (splitFailure) return;
        if (progress.cancelled) {
            splitFailure = XMReaderMakeError(
                XMReaderErrorCancelled, @"TXT import was cancelled.", nil);
            return;
        }
        NSString *baseTitle = XMReaderLimitedString(segmentTitle, 1024);
        if (segmentRange.length == 0) {
            if (ranges.count >= XMTXTMaximumChapterCount) {
                splitFailure = XMReaderMakeError(
                    XMReaderErrorResourceLimit, @"The TXT document produced too many chapters.", nil);
                return;
            }
            [ranges addObject:[NSValue valueWithRange:segmentRange]];
            [titles addObject:baseTitle];
            return;
        }
        NSUInteger location = segmentRange.location;
        NSUInteger segmentEnd = NSMaxRange(segmentRange);
        NSUInteger part = 0;
        while (location < segmentEnd) {
            if (ranges.count >= XMTXTMaximumChapterCount) {
                splitFailure = XMReaderMakeError(
                    XMReaderErrorResourceLimit, @"The TXT document produced too many chapters.", nil);
                return;
            }
            NSUInteger length = MIN(XMTXTTargetChapterCharacters, segmentEnd - location);
            NSRange safeRange = [text rangeOfComposedCharacterSequencesForRange:
                NSMakeRange(location, length)];
            if (safeRange.location < location) {
                NSUInteger delta = location - safeRange.location;
                safeRange.location = location;
                safeRange.length -= MIN(delta, safeRange.length);
            }
            if (NSMaxRange(safeRange) > segmentEnd) {
                safeRange.length = segmentEnd - safeRange.location;
            }
            if (safeRange.length == 0) {
                splitFailure = XMReaderMakeError(
                    XMReaderErrorInvalidDocument, @"The TXT chapter boundaries are invalid.", nil);
                return;
            }
            [ranges addObject:[NSValue valueWithRange:safeRange]];
            NSString *title = part == 0 ? baseTitle :
                [NSString stringWithFormat:@"%@（续 %lu）", baseTitle, (unsigned long)part + 1];
            [titles addObject:XMReaderLimitedString(title, 1024)];
            location = NSMaxRange(safeRange);
            part += 1;
        }
    };

    if (matches.count > 0) {
        if (matches.firstObject.range.location > 0) {
            NSRange prefaceRange = NSMakeRange(0, matches.firstObject.range.location);
            NSString *preface = [text substringWithRange:prefaceRange];
            if ([preface stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet].length > 0) {
                appendSegment(prefaceRange, @"正文");
            }
        }
        [matches enumerateObjectsUsingBlock:^(NSTextCheckingResult *match, NSUInteger index, BOOL *stop) {
            if (splitFailure) {
                *stop = YES;
                return;
            }
            NSUInteger end = index + 1 < matches.count ? matches[index + 1].range.location : text.length;
            NSUInteger start = NSMaxRange(match.range);
            while (start < end &&
                   [NSCharacterSet.newlineCharacterSet characterIsMember:[text characterAtIndex:start]]) {
                start += 1;
            }
            NSString *title = [[text substringWithRange:match.range]
                stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            appendSegment(NSMakeRange(start, end - start),
                          title.length > 0 ? title : [NSString stringWithFormat:@"第 %lu 章",
                                                     (unsigned long)index + 1]);
        }];
    } else {
        if (text.length > 0) appendSegment(NSMakeRange(0, text.length), bookTitle);
    }
    if (splitFailure) {
        if (error) *error = splitFailure;
        return nil;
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
