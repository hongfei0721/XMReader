#import "XMReaderUtilities.h"
#import <CommonCrypto/CommonDigest.h>
#import <DTFoundation/DTHTMLParser.h>
#import <ImageIO/ImageIO.h>
#include <math.h>

static const NSUInteger XMReaderMaximumSanitizedHTMLCharacters = 32 * 1024 * 1024;

static BOOL XMReaderHTMLEscapedCharacterCount(NSString *string,
                                               NSUInteger maximumCount,
                                               NSUInteger *escapedCount) {
    NSUInteger count = 0;
    for (NSUInteger index = 0; index < string.length; index++) {
        NSUInteger encodedLength = 1;
        switch ([string characterAtIndex:index]) {
            case '&': encodedLength = 5; break;
            case '<':
            case '>': encodedLength = 4; break;
            case '"': encodedLength = 6; break;
            case '\'': encodedLength = 5; break;
            default: break;
        }
        if (encodedLength > maximumCount - count) return NO;
        count += encodedLength;
    }
    if (escapedCount) *escapedCount = count;
    return YES;
}

NSError *XMReaderMakeError(XMReaderErrorCode code,
                           NSString *description,
                           NSError *underlyingError) {
    NSMutableDictionary *userInfo = [NSMutableDictionary dictionary];
    userInfo[NSLocalizedDescriptionKey] = description ?: @"XMReader failed to open this document.";
    if (underlyingError) {
        userInfo[NSUnderlyingErrorKey] = underlyingError;
    }
    return [NSError errorWithDomain:XMReaderErrorDomain code:code userInfo:userInfo];
}

NSString *XMReaderHTMLStringByEscaping(NSString *string) {
    if (string.length == 0) {
        return @"";
    }
    NSMutableString *escaped = [string mutableCopy];
    [escaped replaceOccurrencesOfString:@"&" withString:@"&amp;" options:0 range:NSMakeRange(0, escaped.length)];
    [escaped replaceOccurrencesOfString:@"<" withString:@"&lt;" options:0 range:NSMakeRange(0, escaped.length)];
    [escaped replaceOccurrencesOfString:@">" withString:@"&gt;" options:0 range:NSMakeRange(0, escaped.length)];
    [escaped replaceOccurrencesOfString:@"\"" withString:@"&quot;" options:0 range:NSMakeRange(0, escaped.length)];
    [escaped replaceOccurrencesOfString:@"'" withString:@"&#39;" options:0 range:NSMakeRange(0, escaped.length)];
    return escaped;
}

NSString *XMReaderXMLLocalName(NSString *qualifiedName) {
    NSArray<NSString *> *components = [qualifiedName componentsSeparatedByString:@":"];
    return components.lastObject.lowercaseString ?: qualifiedName.lowercaseString;
}

NSURL *XMReaderSafeChildURL(NSURL *rootURL, NSString *relativePath) {
    if (!rootURL.isFileURL || relativePath.length == 0 || [relativePath hasPrefix:@"/"] ||
        [relativePath hasPrefix:@"\\"]) {
        return nil;
    }
    NSString *decoded = relativePath.stringByRemovingPercentEncoding ?: relativePath;
    decoded = [decoded stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
    NSArray<NSString *> *parts = [decoded componentsSeparatedByString:@"/"];
    for (NSString *part in parts) {
        if ([part isEqualToString:@".."] || [part isEqualToString:@"."] || [part containsString:@"\0"]) {
            return nil;
        }
    }
    NSURL *standardRoot = rootURL.URLByStandardizingPath;
    NSURL *candidate = [rootURL URLByAppendingPathComponent:decoded].URLByStandardizingPath;
    NSString *rootPath = [standardRoot.path stringByAppendingString:@"/"];
    if (![candidate.path hasPrefix:rootPath] && ![candidate.path isEqualToString:standardRoot.path]) {
        return nil;
    }
    return candidate;
}

BOOL XMReaderEnsureDirectory(NSURL *URL, NSError **error) {
    return [[NSFileManager defaultManager] createDirectoryAtURL:URL
                                    withIntermediateDirectories:YES
                                                     attributes:nil
                                                          error:error];
}

BOOL XMReaderWriteHTML(NSString *body, NSString *title, NSURL *URL, NSError **error) {
    NSString *document = [NSString stringWithFormat:
        @"<!doctype html><html><head><meta charset=\"utf-8\">"
         "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">"
         "<title>%@</title><style>"
         "html,body{margin:0;padding:0;} body{word-wrap:break-word;}"
         "img,svg{max-width:100%%;height:auto;} table{border-collapse:collapse;max-width:100%%;}"
         "td,th{border:1px solid #999;padding:.3em;} p{margin:.65em 0;}"
         "</style></head><body>%@</body></html>",
        XMReaderHTMLStringByEscaping(title ?: @""), body ?: @""];
    return [document writeToURL:URL atomically:YES encoding:NSUTF8StringEncoding error:error];
}

static BOOL XMReaderWriteBytes(NSOutputStream *stream,
                               const unsigned char *bytes,
                               NSUInteger length,
                               NSError **error) {
    NSUInteger offset = 0;
    while (offset < length) {
        NSInteger written = [stream write:bytes + offset maxLength:length - offset];
        if (written <= 0) {
            if (error) {
                *error = XMReaderMakeError(
                    XMReaderErrorFileUnavailable,
                    @"The staged document could not be written.",
                    stream.streamError);
            }
            return NO;
        }
        offset += (NSUInteger)written;
    }
    return YES;
}

NSString *XMReaderCopyFileAndSHA256(NSURL *sourceURL,
                                    NSURL *destinationURL,
                                    unsigned long long maximumBytes,
                                    NSProgress *progress,
                                    NSError **error) {
    if (!sourceURL.isFileURL || !destinationURL.isFileURL || maximumBytes == 0) {
        if (error) {
            *error = XMReaderMakeError(
                XMReaderErrorFileUnavailable, @"Document staging requires local file URLs.", nil);
        }
        return nil;
    }
    if (!XMReaderEnsureDirectory(destinationURL.URLByDeletingLastPathComponent, error)) {
        return nil;
    }
    [[NSFileManager defaultManager] removeItemAtURL:destinationURL error:nil];

    NSFileHandle *input = [NSFileHandle fileHandleForReadingFromURL:sourceURL error:error];
    if (!input) return nil;
    NSOutputStream *output =
        [NSOutputStream outputStreamToFileAtPath:destinationURL.path append:NO];
    [output open];
    if (output.streamStatus == NSStreamStatusError) {
        [input closeFile];
        if (error) {
            *error = XMReaderMakeError(
                XMReaderErrorFileUnavailable,
                @"The staged document could not be opened.",
                output.streamError);
        }
        [output close];
        [[NSFileManager defaultManager] removeItemAtURL:destinationURL error:nil];
        return nil;
    }

    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    unsigned long long copiedBytes = 0;
    NSError *copyError = nil;
    @try {
        while (!progress.cancelled) {
            @autoreleasepool {
                NSData *chunk = [input readDataOfLength:1024 * 1024];
                if (chunk.length == 0) break;
                if ((unsigned long long)chunk.length > maximumBytes - copiedBytes) {
                    copyError = XMReaderMakeError(
                        XMReaderErrorResourceLimit,
                        @"The document grew beyond its input-size limit while being copied.", nil);
                    break;
                }
                if (!XMReaderWriteBytes(output, chunk.bytes, chunk.length, &copyError)) break;
                CC_SHA256_Update(&context, chunk.bytes, (CC_LONG)chunk.length);
                copiedBytes += chunk.length;
                progress.completedUnitCount += (int64_t)chunk.length;
            }
        }
    } @catch (NSException *exception) {
        copyError = XMReaderMakeError(
            XMReaderErrorFileUnavailable,
            exception.reason ?: @"The document could not be staged.", nil);
    }
    [input closeFile];
    [output close];

    if (!copyError && progress.cancelled) {
        copyError = XMReaderMakeError(
            XMReaderErrorCancelled, @"Document import was cancelled.", nil);
    }
    NSDictionary *attributes = !copyError
        ? [[NSFileManager defaultManager] attributesOfItemAtPath:destinationURL.path
                                                           error:&copyError] : nil;
    if (!copyError &&
        (![attributes[NSFileType] isEqualToString:NSFileTypeRegular] ||
         [attributes fileSize] != copiedBytes)) {
        copyError = XMReaderMakeError(
            XMReaderErrorFileUnavailable,
            @"The staged document failed its size verification.", nil);
    }
    if (copyError) {
        [[NSFileManager defaultManager] removeItemAtURL:destinationURL error:nil];
        if (error) *error = copyError;
        return nil;
    }

    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &context);
    NSMutableString *result =
        [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (NSUInteger index = 0; index < CC_SHA256_DIGEST_LENGTH; index++) {
        [result appendFormat:@"%02x", digest[index]];
    }
    return result;
}

@interface XMHTMLHeadingCollector : NSObject <DTHTMLParserDelegate>
@property (nonatomic, copy) NSString *heading;
@property (nonatomic, copy) NSString *documentTitle;
@property (nonatomic, copy) NSString *currentElement;
@property (nonatomic, strong) NSMutableString *buffer;
@end

@implementation XMHTMLHeadingCollector
- (instancetype)init {
    self = [super init];
    if (self) {
        _heading = @"";
        _documentTitle = @"";
        _currentElement = @"";
        _buffer = [NSMutableString string];
    }
    return self;
}
- (void)parser:(DTHTMLParser *)parser
didStartElement:(NSString *)elementName
    attributes:(NSDictionary *)attributeDict {
    NSString *name = elementName.lowercaseString;
    BOOL heading = [name isEqualToString:@"h1"] || [name isEqualToString:@"h2"] ||
        [name isEqualToString:@"h3"];
    if ((heading && self.heading.length == 0) ||
        ([name isEqualToString:@"title"] && self.documentTitle.length == 0)) {
        self.currentElement = name;
        [self.buffer setString:@""];
    }
}
- (void)parser:(DTHTMLParser *)parser foundCharacters:(NSString *)string {
    if (self.currentElement.length > 0) {
        NSUInteger remaining = 4096 - MIN(self.buffer.length, (NSUInteger)4096);
        if (remaining > 0) {
            [self.buffer appendString:string.length <= remaining
                ? string : [string substringToIndex:remaining]];
        }
    }
}
- (void)parser:(DTHTMLParser *)parser didEndElement:(NSString *)elementName {
    NSString *name = elementName.lowercaseString;
    if ([name isEqualToString:self.currentElement]) {
        NSString *trimmed = [self.buffer stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (trimmed.length > 0) {
            if ([name isEqualToString:@"title"]) {
                self.documentTitle = XMReaderLimitedString(trimmed, 1024);
            } else {
                self.heading = XMReaderLimitedString(trimmed, 1024);
                [parser abortParsing];
            }
        }
        self.currentElement = @"";
    }
}
@end

NSString *XMReaderFirstHTMLHeading(NSData *data) {
    if (data.length == 0) {
        return @"";
    }
    XMHTMLHeadingCollector *collector = [[XMHTMLHeadingCollector alloc] init];
    DTHTMLParser *parser = [[DTHTMLParser alloc] initWithData:data encoding:0];
    parser.delegate = collector;
    [parser parse];
    return collector.heading.length > 0 ? collector.heading : collector.documentTitle;
}

NSString *XMReaderLimitedString(NSString *string, NSUInteger maximumLength) {
    if (![string isKindOfClass:NSString.class] || maximumLength == 0) return @"";
    NSString *trimmed = [string
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length <= maximumLength) return trimmed;
    NSUInteger end = maximumLength;
    if (end > 0 && end < trimmed.length) {
        unichar previous = [trimmed characterAtIndex:end - 1];
        unichar next = [trimmed characterAtIndex:end];
        if (CFStringIsSurrogateHighCharacter(previous) &&
            CFStringIsSurrogateLowCharacter(next)) {
            end -= 1;
        }
    }
    return [trimmed substringToIndex:end];
}

NSString *XMReaderHexColor(UIColor *color) {
    CGFloat red = 0, green = 0, blue = 0, alpha = 0;
    if (![color getRed:&red green:&green blue:&blue alpha:&alpha]) {
        CGFloat white = 0;
        [color getWhite:&white alpha:&alpha];
        red = green = blue = white;
    }
    red = fmin(fmax(red, 0.0), 1.0);
    green = fmin(fmax(green, 0.0), 1.0);
    blue = fmin(fmax(blue, 0.0), 1.0);
    return [NSString stringWithFormat:@"#%02lx%02lx%02lx",
            lround(red * 255.0), lround(green * 255.0), lround(blue * 255.0)];
}

NSString *XMReaderSanitizedFileName(NSString *name) {
    NSCharacterSet *forbidden = [NSCharacterSet characterSetWithCharactersInString:@"/\\:?%*|\"<>\0"];
    NSArray<NSString *> *parts = [name componentsSeparatedByCharactersInSet:forbidden];
    NSString *result = [parts componentsJoinedByString:@"_"];
    return result.length > 0 ? result : @"document";
}

static NSURL *XMReaderSafeHTMLResourceURL(NSString *reference,
                                           NSURL *baseURL,
                                           NSURL *allowedRootURL) {
    NSString *trimmed = [reference
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0 || [trimmed hasPrefix:@"#"]) return nil;
    NSString *normalized = [trimmed stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
    NSURL *resolved =
        [NSURL URLWithString:normalized relativeToURL:baseURL].absoluteURL.URLByStandardizingPath;
    if (!resolved.isFileURL ||
        (resolved.host.length > 0 && ![resolved.host.lowercaseString isEqualToString:@"localhost"])) {
        return nil;
    }
    NSURL *root = allowedRootURL.URLByStandardizingPath.URLByResolvingSymlinksInPath;
    resolved = resolved.URLByResolvingSymlinksInPath;
    NSString *rootPrefix = [root.path stringByAppendingString:@"/"];
    if (![resolved.path isEqualToString:root.path] && ![resolved.path hasPrefix:rootPrefix]) {
        return nil;
    }
    NSDictionary *attributes =
        [[NSFileManager defaultManager] attributesOfItemAtPath:resolved.path error:nil];
    if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular]) return nil;
    return resolved;
}

BOOL XMReaderFileIsSafeImageAtURL(NSURL *URL) {
    NSString *extension = URL.pathExtension.lowercaseString;
    if ([extension isEqualToString:@"svg"] || [extension isEqualToString:@"xml"] ||
        [extension isEqualToString:@"html"] || [extension isEqualToString:@"xhtml"]) {
        return NO;
    }
    NSDictionary *attributes =
        [[NSFileManager defaultManager] attributesOfItemAtPath:URL.path error:nil];
    if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular] ||
        [attributes fileSize] > 32 * 1024 * 1024) {
        return NO;
    }
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)URL, NULL);
    if (!source) return NO;
    size_t imageCount = CGImageSourceGetCount(source);
    if (imageCount == 0 || imageCount > 128) {
        CFRelease(source);
        return NO;
    }
    unsigned long long totalPixels = 0;
    BOOL safe = YES;
    for (size_t index = 0; index < imageCount; index++) {
        NSDictionary *properties =
            CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, index, NULL));
        unsigned long long width =
            [properties[(NSString *)kCGImagePropertyPixelWidth] unsignedLongLongValue];
        unsigned long long height =
            [properties[(NSString *)kCGImagePropertyPixelHeight] unsignedLongLongValue];
        if (width == 0 || height == 0 || width > 16384 || height > 16384 ||
            width > 40000000ULL / height) {
            safe = NO;
            break;
        }
        unsigned long long pixels = width * height;
        if (pixels > 80000000ULL - totalPixels) {
            safe = NO;
            break;
        }
        totalPixels += pixels;
    }
    CFRelease(source);
    return safe;
}

static BOOL XMReaderCSSResourceURLIsSafe(NSURL *URL) {
    NSString *extension = URL.pathExtension.lowercaseString;
    if ([extension isEqualToString:@"svg"] || [extension isEqualToString:@"xml"] ||
        [extension isEqualToString:@"html"] || [extension isEqualToString:@"xhtml"]) {
        return NO;
    }
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)URL, NULL);
    if (!source) return YES; // Non-image resources such as local fonts remain allowed.
    CFRelease(source);
    return XMReaderFileIsSafeImageAtURL(URL);
}

static BOOL XMReaderHTMLLinkIsSafe(NSString *reference,
                                   NSURL *baseURL,
                                   NSURL *allowedRootURL) {
    NSString *trimmed = [reference
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0 || [trimmed hasPrefix:@"#"]) return YES;
    NSURL *URL = [NSURL URLWithString:trimmed relativeToURL:baseURL].absoluteURL;
    NSString *scheme = URL.scheme.lowercaseString;
    if ([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"] ||
        [scheme isEqualToString:@"mailto"] || [scheme isEqualToString:@"tel"]) {
        return YES;
    }
    return XMReaderSafeHTMLResourceURL(trimmed, baseURL, allowedRootURL) != nil;
}

static NSArray<NSTextCheckingResult *> *XMReaderLimitedRegexMatches(
    NSRegularExpression *expression,
    NSString *string,
    NSUInteger maximumCount,
    BOOL *exceededLimit) {
    NSMutableArray<NSTextCheckingResult *> *matches = [NSMutableArray array];
    __block BOOL exceeded = NO;
    [expression enumerateMatchesInString:string
                                 options:0
                                   range:NSMakeRange(0, string.length)
                              usingBlock:^(NSTextCheckingResult *result,
                                           NSMatchingFlags flags,
                                           BOOL *stop) {
        if (!result) return;
        if (matches.count >= maximumCount) {
            exceeded = YES;
            *stop = YES;
            return;
        }
        [matches addObject:result];
    }];
    if (exceededLimit) *exceededLimit = exceeded;
    return matches;
}

static NSString *XMReaderSanitizedCSS(NSString *CSS,
                                      NSURL *baseURL,
                                      NSURL *allowedRootURL,
                                      NSMutableDictionary<NSString *, NSNumber *> *resourceSafetyByURL) {
    if (CSS.length == 0) return @"";
    static const NSUInteger maximumCSSCharacters = 4 * 1024 * 1024;
    if (CSS.length > maximumCSSCharacters) return @"";
    NSMutableString *result = [CSS mutableCopy];
    NSRegularExpression *comments = [NSRegularExpression
        regularExpressionWithPattern:@"/\\*.*?\\*/"
                              options:NSRegularExpressionDotMatchesLineSeparators
                                error:nil];
    [comments replaceMatchesInString:result options:0 range:NSMakeRange(0, result.length)
                        withTemplate:@""];
    NSRegularExpression *hexEscapes = [NSRegularExpression
        regularExpressionWithPattern:@"\\\\([0-9a-fA-F]{1,6})[\\t\\n\\r\\f ]?"
                              options:0
                                error:nil];
    BOOL exceededMatchLimit = NO;
    NSArray<NSTextCheckingResult *> *escapeMatches =
        XMReaderLimitedRegexMatches(hexEscapes, result, 16384, &exceededMatchLimit);
    if (exceededMatchLimit) return @"";
    for (NSTextCheckingResult *match in escapeMatches.reverseObjectEnumerator) {
        NSString *hex = [result substringWithRange:[match rangeAtIndex:1]];
        unsigned int value = 0;
        [[NSScanner scannerWithString:hex] scanHexInt:&value];
        NSString *replacement = @"";
        if (value > 0 && value <= 0xFFFF && !(value >= 0xD800 && value <= 0xDFFF)) {
            replacement = [NSString stringWithFormat:@"%C", (unichar)value];
        } else if (value > 0xFFFF && value <= 0x10FFFF) {
            uint32_t scalar = value - 0x10000;
            unichar pair[] = {
                (unichar)(0xD800 + (scalar >> 10)),
                (unichar)(0xDC00 + (scalar & 0x3FF))
            };
            replacement = [NSString stringWithCharacters:pair length:2];
        }
        [result replaceCharactersInRange:match.range withString:replacement];
    }
    NSRegularExpression *simpleEscapes = [NSRegularExpression
        regularExpressionWithPattern:@"\\\\(.)"
                              options:NSRegularExpressionDotMatchesLineSeparators
                                error:nil];
    [simpleEscapes replaceMatchesInString:result options:0 range:NSMakeRange(0, result.length)
                             withTemplate:@"$1"];
    NSRegularExpression *imports = [NSRegularExpression
        regularExpressionWithPattern:@"(?is)@import\\s+(?:url\\([^;]*\\)|[\"'][^\"']*[\"'])\\s*;?"
                              options:0
                                error:nil];
    [imports replaceMatchesInString:result options:0 range:NSMakeRange(0, result.length)
                       withTemplate:@""];
    NSRegularExpression *URLs = [NSRegularExpression
        regularExpressionWithPattern:@"(?is)url\\(\\s*([\"']?)(.*?)\\1\\s*\\)"
                              options:0
                                error:nil];
    if (!resourceSafetyByURL) resourceSafetyByURL = [NSMutableDictionary dictionary];
    NSArray<NSTextCheckingResult *> *matches =
        XMReaderLimitedRegexMatches(URLs, result, 16384, &exceededMatchLimit);
    if (exceededMatchLimit) return @"";
    for (NSTextCheckingResult *match in matches.reverseObjectEnumerator) {
        if (match.numberOfRanges < 3) continue;
        NSString *reference = [result substringWithRange:[match rangeAtIndex:2]];
        NSURL *resourceURL = XMReaderSafeHTMLResourceURL(reference, baseURL, allowedRootURL);
        NSDictionary *attributes = resourceURL
            ? [[NSFileManager defaultManager] attributesOfItemAtPath:resourceURL.path error:nil] : nil;
        NSString *resourceKey = resourceURL.absoluteString;
        NSNumber *cachedSafety = resourceKey ? resourceSafetyByURL[resourceKey] : nil;
        if (!cachedSafety && resourceKey) {
            if (resourceSafetyByURL.count >= 4096) return @"";
            cachedSafety = @([attributes fileSize] <= 8 * 1024 * 1024 &&
                             XMReaderCSSResourceURLIsSafe(resourceURL));
            resourceSafetyByURL[resourceKey] = cachedSafety;
        }
        NSString *replacement = resourceURL && cachedSafety.boolValue
            ? [NSString stringWithFormat:@"url(\"%@\")",
               XMReaderHTMLStringByEscaping(resourceURL.absoluteString)]
            : @"url(\"\")";
        NSUInteger retainedLength = result.length - match.range.length;
        if (retainedLength > maximumCSSCharacters ||
            replacement.length > maximumCSSCharacters - retainedLength) {
            return @"";
        }
        [result replaceCharactersInRange:match.range withString:replacement];
    }
    NSUInteger lessThanCount = 0;
    for (NSUInteger index = 0; index < result.length; index++) {
        if ([result characterAtIndex:index] == '<') lessThanCount += 1;
    }
    if (lessThanCount > (maximumCSSCharacters - result.length) / 3) return @"";
    [result replaceOccurrencesOfString:@"<"
                            withString:@"\\3c "
                               options:0
                                 range:NSMakeRange(0, result.length)];
    return result;
}

@interface XMHTMLSanitizer : NSObject <DTHTMLParserDelegate>
@property (nonatomic, strong) NSURL *baseURL;
@property (nonatomic, strong) NSURL *allowedRootURL;
@property (nonatomic, strong) NSMutableString *output;
@property (nonatomic, strong) NSMutableString *styleBuffer;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *ignoredEndCounts;
@property (nonatomic, strong) NSMutableSet<NSString *> *processedStylesheetURLs;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *imageSafetyByURL;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *CSSResourceSafetyByURL;
@property (nonatomic, assign) NSUInteger suppressionDepth;
@property (nonatomic, assign) NSUInteger styleDepth;
@property (nonatomic, assign) NSUInteger elementDepth;
@property (nonatomic, assign) NSUInteger elementCount;
@property (nonatomic, assign) NSUInteger linkedStylesheetCount;
@property (nonatomic, assign) NSUInteger linkedStylesheetBytes;
@property (nonatomic, assign) NSUInteger inputCharacterCount;
@property (nonatomic, strong) NSError *sanitizationError;
@end

@implementation XMHTMLSanitizer

- (instancetype)initWithBaseURL:(NSURL *)baseURL allowedRootURL:(NSURL *)allowedRootURL {
    self = [super init];
    if (self) {
        _baseURL = baseURL;
        _allowedRootURL = allowedRootURL;
        _output = [NSMutableString stringWithString:@"<!doctype html>"];
        _styleBuffer = [NSMutableString string];
        _ignoredEndCounts = [NSMutableDictionary dictionary];
        _processedStylesheetURLs = [NSMutableSet set];
        _imageSafetyByURL = [NSMutableDictionary dictionary];
        _CSSResourceSafetyByURL = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)stopParser:(DTHTMLParser *)parser description:(NSString *)description {
    if (self.sanitizationError) return;
    self.sanitizationError =
        XMReaderMakeError(XMReaderErrorResourceLimit, description, nil);
    [parser abortParsing];
}

- (BOOL)appendOutput:(NSString *)string parser:(DTHTMLParser *)parser {
    if (self.output.length > XMReaderMaximumSanitizedHTMLCharacters ||
        string.length > XMReaderMaximumSanitizedHTMLCharacters - self.output.length) {
        [self stopParser:parser description:@"Sanitized chapter output exceeds the memory budget."];
        return NO;
    }
    [self.output appendString:string];
    return YES;
}

- (BOOL)appendEscapedText:(NSString *)string parser:(DTHTMLParser *)parser {
    NSUInteger remaining = XMReaderMaximumSanitizedHTMLCharacters -
        MIN(self.output.length, XMReaderMaximumSanitizedHTMLCharacters);
    if (!XMReaderHTMLEscapedCharacterCount(string, remaining, NULL)) {
        [self stopParser:parser description:@"Sanitized chapter output exceeds the memory budget."];
        return NO;
    }
    return [self appendOutput:XMReaderHTMLStringByEscaping(string) parser:parser];
}

- (BOOL)isResourceAttribute:(NSString *)attribute element:(NSString *)element {
    if ([attribute isEqualToString:@"src"] || [attribute isEqualToString:@"poster"] ||
        [attribute isEqualToString:@"data"] || [attribute isEqualToString:@"background"] ||
        [attribute isEqualToString:@"xlink:href"]) {
        return YES;
    }
    return [attribute isEqualToString:@"href"] &&
        ([element isEqualToString:@"link"] || [element isEqualToString:@"image"] ||
         [element isEqualToString:@"use"]);
}

- (BOOL)isSafeImageURL:(NSURL *)URL parser:(DTHTMLParser *)parser {
    NSString *key = URL.absoluteString;
    NSNumber *cached = self.imageSafetyByURL[key];
    if (cached) return cached.boolValue;
    if (self.imageSafetyByURL.count >= 4096) {
        [self stopParser:parser description:@"The chapter references too many image resources."];
        return NO;
    }
    BOOL safe = XMReaderFileIsSafeImageAtURL(URL);
    self.imageSafetyByURL[key] = @(safe);
    return safe;
}

- (NSString *)sanitizedLinkedStylesheet:(NSString *)reference parser:(DTHTMLParser *)parser {
    self.linkedStylesheetCount += 1;
    if (self.linkedStylesheetCount > 128) {
        [self stopParser:parser description:@"The chapter references too many stylesheets."];
        return nil;
    }
    NSURL *stylesheetURL = XMReaderSafeHTMLResourceURL(reference, self.baseURL, self.allowedRootURL);
    if (!stylesheetURL) return nil;
    NSString *stylesheetKey = stylesheetURL.absoluteString;
    if ([self.processedStylesheetURLs containsObject:stylesheetKey]) return nil;
    [self.processedStylesheetURLs addObject:stylesheetKey];
    NSDictionary *attributes =
        [[NSFileManager defaultManager] attributesOfItemAtPath:stylesheetURL.path error:nil];
    NSUInteger stylesheetBytes = (NSUInteger)[attributes fileSize];
    if (stylesheetBytes > 2 * 1024 * 1024) return nil;
    if (stylesheetBytes > 8 * 1024 * 1024 - self.linkedStylesheetBytes) {
        [self stopParser:parser description:@"Linked stylesheets exceed the chapter resource budget."];
        return nil;
    }
    self.linkedStylesheetBytes += stylesheetBytes;
    NSData *data = [NSData dataWithContentsOfURL:stylesheetURL options:NSDataReadingMappedIfSafe error:nil];
    if (!data) return nil;
    NSString *CSS = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!CSS) CSS = [[NSString alloc] initWithData:data encoding:NSUTF16StringEncoding];
    return CSS ? XMReaderSanitizedCSS(
        CSS, stylesheetURL, self.allowedRootURL, self.CSSResourceSafetyByURL) : nil;
}

- (void)parser:(DTHTMLParser *)parser
didStartElement:(NSString *)elementName
    attributes:(NSDictionary *)attributeDict {
    self.elementDepth += 1;
    self.elementCount += 1;
    for (NSString *key in attributeDict) {
        NSString *value = [attributeDict[key] description] ?: @"";
        if (key.length > 1024 || value.length > 1024 * 1024 ||
            key.length > 16 * 1024 * 1024 - self.inputCharacterCount ||
            value.length > 16 * 1024 * 1024 - self.inputCharacterCount - key.length) {
            [self stopParser:parser description:@"The chapter attributes exceed safety limits."];
            return;
        }
        self.inputCharacterCount += key.length + value.length;
    }
    if (self.elementDepth > 256 || self.elementCount > 200000 ||
        attributeDict.count > 1024) {
        [self stopParser:parser description:@"The chapter exceeds HTML structural safety limits."];
        return;
    }
    if (self.suppressionDepth > 0) {
        self.suppressionDepth += 1;
        return;
    }
    NSString *element = elementName.lowercaseString;
    if ([element isEqualToString:@"link"] || [element isEqualToString:@"meta"]) {
        NSString *relationship = [attributeDict[@"rel"] lowercaseString];
        NSString *CSS = [element isEqualToString:@"link"] &&
            [relationship containsString:@"stylesheet"]
            ? [self sanitizedLinkedStylesheet:attributeDict[@"href"] parser:parser] : nil;
        if (CSS.length > 0) {
            if (![self appendOutput:[NSString stringWithFormat:@"<style>%@</style>", CSS]
                             parser:parser]) return;
        }
        self.ignoredEndCounts[element] =
            @([self.ignoredEndCounts[element] unsignedIntegerValue] + 1);
        return;
    }
    static NSSet<NSString *> *blockedElements;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        blockedElements = [NSSet setWithObjects:
            @"script", @"iframe", @"object", @"embed", @"base",
            @"video", @"audio", @"source", @"track", nil];
    });
    if ([blockedElements containsObject:element]) {
        self.suppressionDepth = 1;
        return;
    }
    if (![self appendOutput:[@"<" stringByAppendingString:element] parser:parser]) return;
    NSArray<NSString *> *keys = [[attributeDict allKeys]
        sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    for (NSString *rawKey in keys) {
        NSString *key = rawKey.lowercaseString;
        NSString *value = [attributeDict[rawKey] description] ?: @"";
        if ([key hasPrefix:@"on"] || [key isEqualToString:@"srcdoc"] ||
            [key isEqualToString:@"srcset"] || [key isEqualToString:@"ping"] ||
            [key isEqualToString:@"action"] || [key isEqualToString:@"formaction"]) {
            continue;
        }
        if ([self isResourceAttribute:key element:element]) {
            NSURL *resourceURL =
                XMReaderSafeHTMLResourceURL(value, self.baseURL, self.allowedRootURL);
            BOOL requiresSafeImage =
                [element isEqualToString:@"img"] || [element isEqualToString:@"image"] ||
                [key isEqualToString:@"background"] || [key isEqualToString:@"poster"];
            if (!resourceURL ||
                (requiresSafeImage && ![self isSafeImageURL:resourceURL parser:parser])) {
                if (self.sanitizationError) return;
                continue;
            }
        } else if ([key isEqualToString:@"href"]) {
            if (!XMReaderHTMLLinkIsSafe(value, self.baseURL, self.allowedRootURL)) continue;
        } else if ([key isEqualToString:@"style"]) {
            if (value.length > 2 * 1024 * 1024) {
                [self stopParser:parser description:@"An inline style exceeds the safety limit."];
                return;
            }
            value = XMReaderSanitizedCSS(
                value, self.baseURL, self.allowedRootURL, self.CSSResourceSafetyByURL);
        }
        NSUInteger fixedLength = key.length + 4;
        NSUInteger remaining = XMReaderMaximumSanitizedHTMLCharacters -
            MIN(self.output.length, XMReaderMaximumSanitizedHTMLCharacters);
        if (fixedLength > remaining ||
            !XMReaderHTMLEscapedCharacterCount(
                value, remaining - fixedLength, NULL)) {
            [self stopParser:parser description:@"Sanitized chapter output exceeds the memory budget."];
            return;
        }
        NSString *attribute = [NSString stringWithFormat:@" %@=\"%@\"",
            key, XMReaderHTMLStringByEscaping(value)];
        if (![self appendOutput:attribute parser:parser]) return;
    }
    if (![self appendOutput:@">" parser:parser]) return;
    if ([element isEqualToString:@"style"]) {
        self.styleDepth += 1;
        [self.styleBuffer setString:@""];
    }
}

- (void)parser:(DTHTMLParser *)parser foundCharacters:(NSString *)string {
    if (string.length > 16 * 1024 * 1024 - self.inputCharacterCount) {
        [self stopParser:parser description:@"The chapter text exceeds safety limits."];
        return;
    }
    self.inputCharacterCount += string.length;
    if (self.suppressionDepth > 0) return;
    if (self.styleDepth > 0) {
        if (self.styleBuffer.length > 2 * 1024 * 1024 ||
            string.length > 2 * 1024 * 1024 - self.styleBuffer.length) {
            [self stopParser:parser description:@"An inline stylesheet exceeds the safety limit."];
            return;
        }
        [self.styleBuffer appendString:string];
    } else {
        [self appendEscapedText:string parser:parser];
    }
}

- (void)parser:(DTHTMLParser *)parser foundCDATA:(NSData *)CDATABlock {
    NSString *string = [[NSString alloc] initWithData:CDATABlock encoding:NSUTF8StringEncoding] ?: @"";
    if (string.length > 16 * 1024 * 1024 - self.inputCharacterCount) {
        [self stopParser:parser description:@"The chapter text exceeds safety limits."];
        return;
    }
    self.inputCharacterCount += string.length;
    if (self.suppressionDepth > 0) return;
    if (self.styleDepth > 0) {
        if (self.styleBuffer.length > 2 * 1024 * 1024 ||
            string.length > 2 * 1024 * 1024 - self.styleBuffer.length) {
            [self stopParser:parser description:@"An inline stylesheet exceeds the safety limit."];
            return;
        }
        [self.styleBuffer appendString:string];
    } else {
        [self appendEscapedText:string parser:parser];
    }
}

- (void)parser:(DTHTMLParser *)parser didEndElement:(NSString *)elementName {
    if (self.suppressionDepth > 0) {
        self.suppressionDepth -= 1;
        if (self.elementDepth > 0) self.elementDepth -= 1;
        return;
    }
    NSString *element = elementName.lowercaseString;
    NSUInteger ignoredCount = [self.ignoredEndCounts[element] unsignedIntegerValue];
    if (ignoredCount > 0) {
        if (ignoredCount == 1) {
            [self.ignoredEndCounts removeObjectForKey:element];
        } else {
            self.ignoredEndCounts[element] = @(ignoredCount - 1);
        }
        if (self.elementDepth > 0) self.elementDepth -= 1;
        return;
    }
    if ([element isEqualToString:@"style"] && self.styleDepth > 0) {
        NSString *CSS =
            XMReaderSanitizedCSS(
                self.styleBuffer, self.baseURL, self.allowedRootURL,
                self.CSSResourceSafetyByURL);
        if (![self appendOutput:CSS parser:parser]) return;
        [self.styleBuffer setString:@""];
        self.styleDepth -= 1;
    }
    [self appendOutput:[NSString stringWithFormat:@"</%@>", element] parser:parser];
    if (self.elementDepth > 0) self.elementDepth -= 1;
}

@end

BOOL XMReaderSanitizeHTMLAtURL(NSURL *URL, NSURL *allowedRootURL, NSError **error) {
    if (!URL.isFileURL || !allowedRootURL.isFileURL ||
        !XMReaderSafeHTMLResourceURL(URL.absoluteString, URL, allowedRootURL)) {
        if (error) *error = XMReaderMakeError(XMReaderErrorUnsafeArchive,
                                               @"HTML content is outside the prepared book directory.", nil);
        return NO;
    }
    NSDictionary *attributes =
        [[NSFileManager defaultManager] attributesOfItemAtPath:URL.path error:error];
    if (!attributes) return NO;
    if ([attributes fileSize] > 32 * 1024 * 1024) {
        if (error) *error = XMReaderMakeError(XMReaderErrorResourceLimit,
                                               @"A chapter is too large to render safely.", nil);
        return NO;
    }
    NSData *data = [NSData dataWithContentsOfURL:URL options:NSDataReadingMappedIfSafe error:error];
    if (!data) return NO;
    XMHTMLSanitizer *sanitizer =
        [[XMHTMLSanitizer alloc] initWithBaseURL:URL allowedRootURL:allowedRootURL];
    DTHTMLParser *parser = [[DTHTMLParser alloc] initWithData:data encoding:0];
    parser.delegate = sanitizer;
    if (![parser parse]) {
        if (error) *error = sanitizer.sanitizationError ?: XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"The chapter HTML could not be sanitized.",
            parser.parserError);
        return NO;
    }
    return [sanitizer.output writeToURL:URL
                             atomically:YES
                               encoding:NSUTF8StringEncoding
                                  error:error];
}
