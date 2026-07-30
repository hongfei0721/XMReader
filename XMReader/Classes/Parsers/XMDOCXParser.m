#import "XMDOCXParser.h"
#import "XMArchiveExtractor.h"
#import "XMBook+Internal.h"
#import "XMChapter+Internal.h"
#import "XMReaderUtilities.h"
#import "XMXMLNode.h"

static const NSUInteger XMDOCXMaximumRelationshipIDCharacters = 1024;
static const NSUInteger XMDOCXMaximumRelationshipTypeCharacters = 512;
static const NSUInteger XMDOCXMaximumRelationshipTargetCharacters = 8192;
static const NSUInteger XMDOCXMaximumRelationshipModeCharacters = 32;
static const NSUInteger XMDOCXMaximumRelationshipCount = 20000;
static const NSUInteger XMDOCXMaximumGeneratedHTMLCharacters = 32 * 1024 * 1024;

static BOOL XMDOCXEscapedCharacterCount(NSString *string,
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

static BOOL XMDOCXAddCharacterCount(NSUInteger value,
                                    NSUInteger maximumCount,
                                    NSUInteger *totalCount) {
    if (value > maximumCount - *totalCount) return NO;
    *totalCount += value;
    return YES;
}

static NSString *XMAttribute(NSDictionary<NSString *, NSString *> *attributes, NSString *name) {
    return attributes[name] ?: attributes[[@"w:" stringByAppendingString:name]] ?:
        attributes[[@"r:" stringByAppendingString:name]] ?: attributes[[@"a:" stringByAppendingString:name]];
}

static BOOL XMOOXMLBoolean(NSDictionary<NSString *, NSString *> *attributes) {
    NSString *value = XMAttribute(attributes, @"val").lowercaseString;
    return value.length == 0 || (![value isEqualToString:@"0"] &&
                                 ![value isEqualToString:@"false"] &&
                                 ![value isEqualToString:@"off"]);
}

static BOOL XMDOCXIsOfficeDocumentRelationship(NSString *type) {
    if (type.length == 0) return NO;
    static NSSet<NSString *> *types;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        types = [NSSet setWithObjects:
            @"http://schemas.openxmlformats.org/officedocument/2006/relationships/officedocument",
            @"http://purl.oclc.org/ooxml/officedocument/relationships/officedocument", nil];
    });
    return [types containsObject:type.lowercaseString];
}

static NSRegularExpression *XMDOCXHeadingExpression(void) {
    static NSRegularExpression *expression;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        expression = [NSRegularExpression
            regularExpressionWithPattern:@"(?:heading|标题)[^0-9]*([1-9])"
                                  options:NSRegularExpressionCaseInsensitive
                                    error:nil];
    });
    return expression;
}

static NSURL *XMDOCXResolveURL(NSURL *rootURL, NSURL *sourceDirectoryURL, NSString *target) {
    if (target.length == 0) return nil;
    NSString *decoded = target.stringByRemovingPercentEncoding ?: target;
    decoded = [[decoded componentsSeparatedByString:@"#"] firstObject];
    if (decoded.length == 0 || [decoded containsString:@"\\"] ||
        [decoded rangeOfString:@":"].location != NSNotFound) {
        return nil;
    }
    BOOL packageAbsolute = [decoded hasPrefix:@"/"];
    while ([decoded hasPrefix:@"/"]) decoded = [decoded substringFromIndex:1];
    NSURL *baseURL = packageAbsolute ? rootURL : sourceDirectoryURL;
    NSURL *URL = [baseURL URLByAppendingPathComponent:decoded]
        .URLByStandardizingPath.URLByResolvingSymlinksInPath;
    NSURL *standardRoot = rootURL.URLByStandardizingPath.URLByResolvingSymlinksInPath;
    NSString *rootPrefix = [standardRoot.path stringByAppendingString:@"/"];
    if (!URL.isFileURL || ![URL.path hasPrefix:rootPrefix]) return nil;
    return URL;
}

static NSData *XMDOCXReadData(NSURL *URL,
                              NSUInteger maximumBytes,
                              BOOL required,
                              NSError **error) {
    NSError *attributesError = nil;
    NSDictionary *attributes =
        [[NSFileManager defaultManager] attributesOfItemAtPath:URL.path error:&attributesError];
    if (!attributes) {
        if (required && error) {
            *error = XMReaderMakeError(
                XMReaderErrorInvalidDocument, @"A required DOCX package part is missing.",
                attributesError);
        }
        return nil;
    }
    if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular]) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"A DOCX package part is not a regular file.", nil);
        return nil;
    }
    if ([attributes fileSize] > maximumBytes) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit, @"A DOCX package part exceeds its safety limit.", nil);
        return nil;
    }
    return [NSData dataWithContentsOfURL:URL options:NSDataReadingMappedIfSafe error:error];
}

@interface XMDOCXBodyParser : NSObject <NSXMLParserDelegate>
@property (nonatomic, copy) NSDictionary<NSString *, NSURL *> *internalRelationships;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *externalRelationships;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *blocks;
@property (nonatomic, strong) NSMutableString *paragraphHTML;
@property (nonatomic, strong) NSMutableString *paragraphText;
@property (nonatomic, copy) NSString *paragraphStyle;
@property (nonatomic, assign) NSInteger outlineLevel;
@property (nonatomic, assign) BOOL paragraphPageBreak;
@property (nonatomic, assign) BOOL inParagraph;
@property (nonatomic, assign) BOOL collectingText;
@property (nonatomic, assign) BOOL bold;
@property (nonatomic, assign) BOOL italic;
@property (nonatomic, assign) BOOL underline;
@property (nonatomic, assign) BOOL strike;
@property (nonatomic, assign) BOOL superscript;
@property (nonatomic, assign) BOOL subscript;
@property (nonatomic, copy) NSString *hyperlink;
@property (nonatomic, assign) NSUInteger deletedDepth;
@property (nonatomic, assign) NSUInteger elementDepth;
@property (nonatomic, assign) NSUInteger elementCount;
@property (nonatomic, assign) NSUInteger characterCount;
@property (nonatomic, assign) NSUInteger generatedHTMLCharacterCount;
@property (nonatomic, strong) NSError *parseError;
@property (nonatomic, strong) NSProgress *progress;
@end

@implementation XMDOCXBodyParser

- (instancetype)init {
    self = [super init];
    if (self) {
        _blocks = [NSMutableArray array];
        _paragraphHTML = [NSMutableString string];
        _paragraphText = [NSMutableString string];
        _outlineLevel = -1;
    }
    return self;
}

- (void)resetRunStyle {
    self.bold = NO;
    self.italic = NO;
    self.underline = NO;
    self.strike = NO;
    self.superscript = NO;
    self.subscript = NO;
}

- (void)stopParser:(NSXMLParser *)parser description:(NSString *)description {
    if (self.parseError) return;
    self.parseError = XMReaderMakeError(XMReaderErrorResourceLimit, description, nil);
    [parser abortParsing];
}

- (BOOL)appendHTMLFragment:(NSString *)fragment parser:(NSXMLParser *)parser {
    if (fragment.length > XMDOCXMaximumGeneratedHTMLCharacters -
        self.generatedHTMLCharacterCount) {
        [self stopParser:parser description:@"The DOCX generated HTML exceeds safety limits."];
        return NO;
    }
    self.generatedHTMLCharacterCount += fragment.length;
    [self.paragraphHTML appendString:fragment];
    return YES;
}

- (void)appendText:(NSString *)text parser:(NSXMLParser *)parser {
    if (self.parseError || self.deletedDepth > 0 || text.length == 0) return;
    NSMutableString *prefix = [NSMutableString string];
    NSMutableString *suffix = [NSMutableString string];
    if (self.bold) {
        [prefix insertString:@"<strong>" atIndex:0];
        [suffix appendString:@"</strong>"];
    }
    if (self.italic) {
        [prefix insertString:@"<em>" atIndex:0];
        [suffix appendString:@"</em>"];
    }
    if (self.underline) {
        [prefix insertString:@"<u>" atIndex:0];
        [suffix appendString:@"</u>"];
    }
    if (self.strike) {
        [prefix insertString:@"<s>" atIndex:0];
        [suffix appendString:@"</s>"];
    }
    if (self.superscript) {
        [prefix insertString:@"<sup>" atIndex:0];
        [suffix appendString:@"</sup>"];
    }
    if (self.subscript) {
        [prefix insertString:@"<sub>" atIndex:0];
        [suffix appendString:@"</sub>"];
    }
    NSUInteger escapedTextLength = 0;
    if (!XMDOCXEscapedCharacterCount(text, XMDOCXMaximumGeneratedHTMLCharacters,
                                     &escapedTextLength)) {
        [self stopParser:parser description:@"The DOCX generated HTML exceeds safety limits."];
        return;
    }
    NSUInteger escapedHyperlinkLength = 0;
    if (self.hyperlink.length > 0 &&
        !XMDOCXEscapedCharacterCount(self.hyperlink,
                                     XMDOCXMaximumGeneratedHTMLCharacters,
                                     &escapedHyperlinkLength)) {
        [self stopParser:parser description:@"The DOCX generated HTML exceeds safety limits."];
        return;
    }
    NSUInteger fragmentLength = 0;
    BOOL fitsBudget =
        XMDOCXAddCharacterCount(prefix.length, XMDOCXMaximumGeneratedHTMLCharacters,
                               &fragmentLength) &&
        XMDOCXAddCharacterCount(suffix.length, XMDOCXMaximumGeneratedHTMLCharacters,
                               &fragmentLength) &&
        XMDOCXAddCharacterCount(escapedTextLength, XMDOCXMaximumGeneratedHTMLCharacters,
                               &fragmentLength);
    if (self.hyperlink.length > 0) {
        fitsBudget = fitsBudget &&
            XMDOCXAddCharacterCount(11, XMDOCXMaximumGeneratedHTMLCharacters,
                                   &fragmentLength) &&
            XMDOCXAddCharacterCount(escapedHyperlinkLength,
                                   XMDOCXMaximumGeneratedHTMLCharacters,
                                   &fragmentLength) &&
            XMDOCXAddCharacterCount(4, XMDOCXMaximumGeneratedHTMLCharacters,
                                   &fragmentLength);
    }
    NSUInteger remaining = XMDOCXMaximumGeneratedHTMLCharacters -
        self.generatedHTMLCharacterCount;
    if (!fitsBudget || fragmentLength > remaining) {
        [self stopParser:parser description:@"The DOCX generated HTML exceeds safety limits."];
        return;
    }

    if (self.hyperlink.length > 0) {
        NSString *opening = [NSString stringWithFormat:@"<a href=\"%@\">",
            XMReaderHTMLStringByEscaping(self.hyperlink)];
        [prefix insertString:opening atIndex:0];
        [suffix appendString:@"</a>"];
    }
    [self.paragraphText appendString:text];
    NSString *escapedText = XMReaderHTMLStringByEscaping(text);
    if (![self appendHTMLFragment:prefix parser:parser] ||
        ![self appendHTMLFragment:escapedText parser:parser] ||
        ![self appendHTMLFragment:suffix parser:parser]) {
        return;
    }
}

- (void)parser:(NSXMLParser *)parser
didStartElement:(NSString *)elementName
   namespaceURI:(NSString *)namespaceURI
  qualifiedName:(NSString *)qName
     attributes:(NSDictionary<NSString *,NSString *> *)attributeDict {
    self.elementDepth += 1;
    self.elementCount += 1;
    if (self.progress.cancelled) {
        if (!self.parseError) {
            self.parseError = XMReaderMakeError(
                XMReaderErrorCancelled, @"DOCX import was cancelled.", nil);
        }
        [parser abortParsing];
        return;
    }
    for (NSString *key in attributeDict) {
        self.characterCount += key.length + [attributeDict[key] length];
    }
    if (self.elementDepth > 256 || self.elementCount > 200000 ||
        attributeDict.count > 1024 || self.characterCount > 16 * 1024 * 1024) {
        [self stopParser:parser description:@"The DOCX body exceeds structural safety limits."];
        return;
    }
    NSString *name = XMReaderXMLLocalName(elementName);
    if ([name isEqualToString:@"del"]) {
        self.deletedDepth += 1;
        return;
    }
    if (self.deletedDepth > 0) return;
    if ([name isEqualToString:@"p"]) {
        self.inParagraph = YES;
        self.paragraphStyle = @"";
        self.outlineLevel = -1;
        self.paragraphPageBreak = NO;
        [self.paragraphHTML setString:@""];
        [self.paragraphText setString:@""];
    } else if ([name isEqualToString:@"r"]) {
        [self resetRunStyle];
    } else if ([name isEqualToString:@"pstyle"]) {
        NSString *style = XMAttribute(attributeDict, @"val") ?: @"";
        if (style.length > 1024) {
            [self stopParser:parser
                 description:@"A DOCX paragraph style exceeds its safety limit."];
            return;
        }
        self.paragraphStyle = style;
    } else if ([name isEqualToString:@"outlinelvl"]) {
        self.outlineLevel = [XMAttribute(attributeDict, @"val") integerValue];
    } else if ([name isEqualToString:@"b"]) {
        self.bold = XMOOXMLBoolean(attributeDict);
    } else if ([name isEqualToString:@"i"]) {
        self.italic = XMOOXMLBoolean(attributeDict);
    } else if ([name isEqualToString:@"u"]) {
        self.underline = XMOOXMLBoolean(attributeDict);
    } else if ([name isEqualToString:@"strike"] || [name isEqualToString:@"dstrike"]) {
        self.strike = XMOOXMLBoolean(attributeDict);
    } else if ([name isEqualToString:@"vertalign"]) {
        NSString *value = XMAttribute(attributeDict, @"val").lowercaseString;
        self.superscript = [value isEqualToString:@"superscript"];
        self.subscript = [value isEqualToString:@"subscript"];
    } else if ([name isEqualToString:@"t"]) {
        self.collectingText = YES;
    } else if ([name isEqualToString:@"tab"]) {
        [self appendText:@"\t" parser:parser];
    } else if ([name isEqualToString:@"br"]) {
        NSString *type = XMAttribute(attributeDict, @"type").lowercaseString;
        if ([type isEqualToString:@"page"]) self.paragraphPageBreak = YES;
        if (![self appendHTMLFragment:@"<br/>" parser:parser]) return;
        [self.paragraphText appendString:@"\n"];
    } else if ([name isEqualToString:@"lastRenderedPageBreak".lowercaseString]) {
        self.paragraphPageBreak = YES;
    } else if ([name isEqualToString:@"hyperlink"]) {
        NSString *relationshipID = XMAttribute(attributeDict, @"id");
        NSString *anchor = XMAttribute(attributeDict, @"anchor");
        if (relationshipID.length > XMDOCXMaximumRelationshipIDCharacters ||
            anchor.length > XMDOCXMaximumRelationshipTargetCharacters) {
            [self stopParser:parser
                 description:@"A DOCX hyperlink exceeds its safety limit."];
            return;
        }
        self.hyperlink = self.externalRelationships[relationshipID] ?:
            self.internalRelationships[relationshipID].absoluteString ?:
            (anchor.length > 0 ? [@"#" stringByAppendingString:anchor] : @"");
    } else if ([name isEqualToString:@"blip"]) {
        NSString *relationshipID = XMAttribute(attributeDict, @"embed");
        if (relationshipID.length > XMDOCXMaximumRelationshipIDCharacters) {
            [self stopParser:parser
                 description:@"A DOCX image relationship exceeds its safety limit."];
            return;
        }
        NSURL *imageURL = self.internalRelationships[relationshipID];
        if (imageURL) {
            NSString *fragment = [NSString stringWithFormat:@"<img src=\"%@\" alt=\"\"/>",
                XMReaderHTMLStringByEscaping(imageURL.absoluteString)];
            if (![self appendHTMLFragment:fragment parser:parser]) return;
            [self.paragraphText appendString:@"\uFFFC"];
        }
    }
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string {
    self.characterCount += string.length;
    if (self.characterCount > 16 * 1024 * 1024) {
        [self stopParser:parser description:@"The DOCX body contains too much text."];
        return;
    }
    if (self.collectingText && self.deletedDepth == 0) {
        [self appendText:string parser:parser];
    }
}

- (void)parser:(NSXMLParser *)parser
 didEndElement:(NSString *)elementName
  namespaceURI:(NSString *)namespaceURI
 qualifiedName:(NSString *)qName {
    NSString *name = XMReaderXMLLocalName(elementName);
    if ([name isEqualToString:@"del"]) {
        if (self.deletedDepth > 0) self.deletedDepth -= 1;
        if (self.elementDepth > 0) self.elementDepth -= 1;
        return;
    }
    if (self.deletedDepth > 0) {
        if (self.elementDepth > 0) self.elementDepth -= 1;
        return;
    }
    if ([name isEqualToString:@"t"]) {
        self.collectingText = NO;
    } else if ([name isEqualToString:@"hyperlink"]) {
        self.hyperlink = @"";
    } else if ([name isEqualToString:@"p"]) {
        NSInteger headingLevel = 0;
        NSString *lowerStyle = self.paragraphStyle.lowercaseString;
        NSTextCheckingResult *headingMatch =
            [XMDOCXHeadingExpression() firstMatchInString:lowerStyle
                                                  options:0
                                                    range:NSMakeRange(0, lowerStyle.length)];
        if (headingMatch.numberOfRanges > 1) {
            headingLevel = [[lowerStyle substringWithRange:[headingMatch rangeAtIndex:1]] integerValue];
        } else if (self.outlineLevel >= 0 && self.outlineLevel <= 8) {
            headingLevel = self.outlineLevel + 1;
        }
        if (self.paragraphText.length > 0 || self.paragraphHTML.length > 0 || self.paragraphPageBreak) {
            if (self.blocks.count >= 20000) {
                [self stopParser:parser description:@"The DOCX body contains too many paragraphs."];
                return;
            }
            NSString *tag = headingLevel > 0
                ? [NSString stringWithFormat:@"h%ld", (long)MIN(headingLevel, 6)] : @"p";
            NSUInteger wrapperLength = tag.length * 2 + 5;
            if (wrapperLength > XMDOCXMaximumGeneratedHTMLCharacters -
                self.generatedHTMLCharacterCount) {
                [self stopParser:parser
                     description:@"The DOCX generated HTML exceeds safety limits."];
                return;
            }
            self.generatedHTMLCharacterCount += wrapperLength;
            NSString *HTML = [NSString stringWithFormat:@"<%@>%@</%@>",
                tag, self.paragraphHTML, tag];
            [self.blocks addObject:@{
                @"html": HTML,
                @"text": [self.paragraphText copy],
                @"heading": @(headingLevel),
                @"pageBreak": @(self.paragraphPageBreak)
            }];
        }
        self.inParagraph = NO;
    }
    if (self.elementDepth > 0) self.elementDepth -= 1;
}

- (void)parser:(NSXMLParser *)parser parseErrorOccurred:(NSError *)parseError {
    if (!self.parseError) self.parseError = parseError;
}

- (void)parser:(NSXMLParser *)parser
foundInternalEntityDeclarationWithName:(NSString *)name
         value:(NSString *)value {
    if (!self.parseError) {
        self.parseError = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"DOCX XML entities are not supported.", nil);
    }
    [parser abortParsing];
}

- (void)parser:(NSXMLParser *)parser
foundExternalEntityDeclarationWithName:(NSString *)name
      publicID:(NSString *)publicID
      systemID:(NSString *)systemID {
    if (!self.parseError) {
        self.parseError = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"External DOCX XML entities are not supported.", nil);
    }
    [parser abortParsing];
}

@end

@implementation XMDOCXParser

- (XMDocumentFormat)format {
    return XMDocumentFormatDOCX;
}

- (XMBook *)parseDocumentAtURL:(NSURL *)sourceURL
                    identifier:(NSString *)identifier
                workDirectoryURL:(NSURL *)workDirectoryURL
                       progress:(NSProgress *)progress
                          error:(NSError **)error {
    NSError *attributesError = nil;
    NSDictionary *sourceAttributes =
        [[NSFileManager defaultManager] attributesOfItemAtPath:sourceURL.path error:&attributesError];
    if (![sourceAttributes[NSFileType] isEqualToString:NSFileTypeRegular]) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorFileUnavailable, @"The DOCX source is not a regular file.", attributesError);
        return nil;
    }
    if ([sourceAttributes fileSize] > XMArchiveLimits.defaultLimits.maximumArchiveBytes) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit, @"The DOCX source exceeds the input-size limit.", nil);
        return nil;
    }
    NSError *handleError = nil;
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:sourceURL error:&handleError];
    if (!handle) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorFileUnavailable, @"The DOCX source could not be opened.", handleError);
        return nil;
    }
    NSData *signature = nil;
    @try {
        signature = [handle readDataOfLength:8];
    } @catch (NSException *exception) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorFileUnavailable, exception.reason ?: @"The DOCX source could not be read.", nil);
    } @finally {
        [handle closeFile];
    }
    if (!signature) return nil;
    const unsigned char *bytes = signature.bytes;
    if (signature.length >= 4 && bytes[0] == 0xD0 && bytes[1] == 0xCF &&
        bytes[2] == 0x11 && bytes[3] == 0xE0) {
        if (error) *error = XMReaderMakeError(XMReaderErrorEncryptedDocument,
                                               @"Encrypted or legacy binary Word files are not supported.", nil);
        return nil;
    }

    NSURL *expandedURL = [workDirectoryURL URLByAppendingPathComponent:@"docx" isDirectory:YES];
    if (!XMReaderEnsureDirectory(expandedURL, error)) return nil;
    if (![XMArchiveExtractor extractArchiveAtURL:sourceURL
                                  toDirectoryURL:expandedURL
                                          limits:XMArchiveLimits.defaultLimits
                                        progress:progress
                                           error:error]) {
        return nil;
    }

    NSURL *documentURL = nil;
    NSURL *rootRelationshipsURL = [expandedURL URLByAppendingPathComponent:@"_rels/.rels"];
    BOOL hasRootRelationships =
        [[NSFileManager defaultManager] fileExistsAtPath:rootRelationshipsURL.path];
    if (hasRootRelationships) {
        NSError *rootReadError = nil;
        NSData *rootRelationshipsData =
            XMDOCXReadData(rootRelationshipsURL, 4 * 1024 * 1024, YES, &rootReadError);
        XMXMLDocument *rootRelationships = rootRelationshipsData
            ? [XMXMLDocument documentWithData:rootRelationshipsData error:&rootReadError] : nil;
        if (!rootRelationships) {
            if (error) *error = rootReadError;
            return nil;
        }
        NSArray<XMXMLNode *> *rootRelationshipNodes =
            [rootRelationships.root descendantsNamed:@"relationship"];
        if (rootRelationshipNodes.count > XMDOCXMaximumRelationshipCount) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorResourceLimit,
                @"The DOCX package contains too many relationships.", nil);
            return nil;
        }
        for (XMXMLNode *relationship in rootRelationshipNodes) {
            if (progress.cancelled) {
                if (error) *error = XMReaderMakeError(
                    XMReaderErrorCancelled, @"DOCX import was cancelled.", nil);
                return nil;
            }
            NSString *relationshipID = relationship.attributes[@"id"];
            NSString *type = relationship.attributes[@"type"];
            NSString *target = relationship.attributes[@"target"];
            NSString *targetModeValue = relationship.attributes[@"targetmode"];
            if (relationshipID.length > XMDOCXMaximumRelationshipIDCharacters ||
                type.length > XMDOCXMaximumRelationshipTypeCharacters ||
                target.length > XMDOCXMaximumRelationshipTargetCharacters ||
                targetModeValue.length > XMDOCXMaximumRelationshipModeCharacters) {
                if (error) *error = XMReaderMakeError(
                    XMReaderErrorResourceLimit,
                    @"A DOCX relationship exceeds its safety limit.", nil);
                return nil;
            }
            NSString *targetMode = targetModeValue.lowercaseString;
            if (!XMDOCXIsOfficeDocumentRelationship(type)) continue;
            if ([targetMode isEqualToString:@"external"]) break;
            documentURL = XMDOCXResolveURL(expandedURL, expandedURL, target);
            break;
        }
        if (!documentURL) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorInvalidDocument,
                @"The DOCX package has no safe officeDocument relationship.", nil);
            return nil;
        }
    } else {
        documentURL = [expandedURL URLByAppendingPathComponent:@"word/document.xml"];
    }
    NSError *documentReadError = nil;
    NSData *documentData =
        XMDOCXReadData(documentURL, 32 * 1024 * 1024, YES, &documentReadError);
    if (!documentData) {
        if (error) *error = documentReadError ?: XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"The DOCX main document part is missing.", nil);
        return nil;
    }
    if (![XMXMLDocument validateXMLData:documentData error:error]) {
        return nil;
    }

    NSMutableDictionary<NSString *, NSURL *> *internalRelationships = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *externalRelationships = [NSMutableDictionary dictionary];
    NSMutableSet<NSString *> *relationshipIDs = [NSMutableSet set];
    NSURL *relationshipsDirectory =
        [documentURL.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"_rels"];
    NSURL *relationshipsURL = [relationshipsDirectory URLByAppendingPathComponent:
        [documentURL.lastPathComponent stringByAppendingString:@".rels"]];
    NSError *relationshipsError = nil;
    NSData *relationshipsData = XMDOCXReadData(
        relationshipsURL, 8 * 1024 * 1024, NO, &relationshipsError);
    XMXMLDocument *relationships = nil;
    if ([[NSFileManager defaultManager] fileExistsAtPath:relationshipsURL.path]) {
        relationships = relationshipsData
            ? [XMXMLDocument documentWithData:relationshipsData error:&relationshipsError] : nil;
        if (!relationships) {
            if (error) *error = relationshipsError;
            return nil;
        }
    }
    NSArray<XMXMLNode *> *relationshipNodes =
        [relationships.root descendantsNamed:@"relationship"];
    if (relationshipNodes.count > XMDOCXMaximumRelationshipCount) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit,
            @"The DOCX package contains too many relationships.", nil);
        return nil;
    }
    for (XMXMLNode *relationship in relationshipNodes) {
        if (progress.cancelled) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorCancelled, @"DOCX import was cancelled.", nil);
            return nil;
        }
        NSString *relationshipID = relationship.attributes[@"id"];
        NSString *type = relationship.attributes[@"type"];
        NSString *target = relationship.attributes[@"target"];
        NSString *targetModeValue = relationship.attributes[@"targetmode"];
        if (relationshipID.length > XMDOCXMaximumRelationshipIDCharacters ||
            type.length > XMDOCXMaximumRelationshipTypeCharacters ||
            target.length > XMDOCXMaximumRelationshipTargetCharacters ||
            targetModeValue.length > XMDOCXMaximumRelationshipModeCharacters) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorResourceLimit,
                @"A DOCX relationship exceeds its safety limit.", nil);
            return nil;
        }
        NSString *targetMode = targetModeValue.lowercaseString;
        if (relationshipID.length == 0) continue;
        if ([relationshipIDs containsObject:relationshipID]) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorInvalidDocument,
                @"The DOCX package contains duplicate relationship IDs.", nil);
            return nil;
        }
        [relationshipIDs addObject:relationshipID];
        if (target.length == 0) continue;
        if ([targetMode isEqualToString:@"external"]) {
            NSURL *externalURL = [NSURL URLWithString:target];
            if ([externalURL.scheme.lowercaseString isEqualToString:@"http"] ||
                [externalURL.scheme.lowercaseString isEqualToString:@"https"] ||
                [externalURL.scheme.lowercaseString isEqualToString:@"mailto"]) {
                externalRelationships[relationshipID] = target;
            }
        } else {
            NSURL *resolved = XMDOCXResolveURL(expandedURL, documentURL.URLByDeletingLastPathComponent, target);
            NSDictionary *resolvedAttributes = resolved
                ? [[NSFileManager defaultManager] attributesOfItemAtPath:resolved.path error:nil] : nil;
            if ([resolvedAttributes[NSFileType] isEqualToString:NSFileTypeRegular]) {
                internalRelationships[relationshipID] = resolved;
            }
        }
    }

    XMDOCXBodyParser *bodyParser = [[XMDOCXBodyParser alloc] init];
    bodyParser.internalRelationships = internalRelationships;
    bodyParser.externalRelationships = externalRelationships;
    bodyParser.progress = progress;
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:documentData];
    parser.shouldProcessNamespaces = NO;
    parser.shouldResolveExternalEntities = NO;
    parser.delegate = bodyParser;
    if (![parser parse]) {
        if (error) {
            NSError *parseError = bodyParser.parseError ?: parser.parserError;
            *error = [parseError.domain isEqualToString:XMReaderErrorDomain]
                ? parseError
                : XMReaderMakeError(XMReaderErrorInvalidDocument,
                                    @"The DOCX body XML is malformed.", parseError);
        }
        return nil;
    }

    NSString *fallbackTitle = XMReaderLimitedString(
        sourceURL.lastPathComponent.stringByDeletingPathExtension ?: @"Untitled", 1024);
    NSString *title = fallbackTitle;
    NSMutableArray<NSString *> *authors = [NSMutableArray array];
    NSMutableDictionary *metadata = [NSMutableDictionary dictionary];
    NSURL *propertiesURL = [expandedURL URLByAppendingPathComponent:@"docProps/core.xml"];
    NSData *propertiesData = XMDOCXReadData(propertiesURL, 2 * 1024 * 1024, NO, nil);
    XMXMLDocument *properties =
        propertiesData ? [XMXMLDocument documentWithData:propertiesData error:nil] : nil;
    NSString *propertyTitle = XMReaderLimitedString(
        [[properties.root descendantsNamed:@"title"] firstObject].text, 1024);
    NSString *creator = XMReaderLimitedString(
        [[properties.root descendantsNamed:@"creator"] firstObject].text, 1024);
    NSString *subject = XMReaderLimitedString(
        [[properties.root descendantsNamed:@"subject"] firstObject].text, 4096);
    if (propertyTitle.length > 0) title = propertyTitle;
    if (creator.length > 0) [authors addObject:creator];
    if (subject.length > 0) metadata[@"subject"] = subject;

    NSMutableArray<NSDictionary *> *chapterPayloads = [NSMutableArray array];
    NSMutableString *currentHTML = [NSMutableString string];
    NSMutableString *currentText = [NSMutableString string];
    __block NSString *currentTitle = title;
    __block NSUInteger generatedHTMLCharacters = 0;
    __block NSError *chapterBudgetError = nil;
    const NSUInteger maximumChapterCount = 2048;
    const NSUInteger maximumHTMLCharacters = 32 * 1024 * 1024;
    void (^flushChapter)(void) = ^{
        if (currentHTML.length == 0 || chapterBudgetError) return;
        if (chapterPayloads.count >= maximumChapterCount ||
            generatedHTMLCharacters > maximumHTMLCharacters ||
            currentHTML.length > maximumHTMLCharacters - generatedHTMLCharacters) {
            chapterBudgetError = XMReaderMakeError(
                XMReaderErrorResourceLimit, @"DOCX chapter output exceeds safety limits.", nil);
            return;
        }
        generatedHTMLCharacters += currentHTML.length;
        [chapterPayloads addObject:@{
            @"title": currentTitle ?: title,
            @"html": [currentHTML copy],
            @"length": @(currentText.length)
        }];
        [currentHTML setString:@""];
        [currentText setString:@""];
    };
    for (NSDictionary *block in bodyParser.blocks) {
        if (progress.cancelled) {
            chapterBudgetError = XMReaderMakeError(
                XMReaderErrorCancelled, @"DOCX import was cancelled.", nil);
            break;
        }
        NSInteger heading = [block[@"heading"] integerValue];
        BOOL pageBreak = [block[@"pageBreak"] boolValue];
        if ((heading > 0 || pageBreak) && currentHTML.length > 0) {
            flushChapter();
            if (chapterBudgetError) break;
        }
        if (heading > 0 && [block[@"text"] length] > 0) {
            currentTitle = XMReaderLimitedString(block[@"text"], 1024);
        } else if (chapterPayloads.count > 0 && currentHTML.length == 0) {
            currentTitle = [NSString stringWithFormat:@"第 %lu 部分",
                            (unsigned long)chapterPayloads.count + 1];
        }
        NSString *blockHTML = block[@"html"];
        NSUInteger accumulatedCharacters = generatedHTMLCharacters + currentHTML.length;
        if (accumulatedCharacters > maximumHTMLCharacters ||
            blockHTML.length > maximumHTMLCharacters - accumulatedCharacters) {
            chapterBudgetError = XMReaderMakeError(
                XMReaderErrorResourceLimit, @"DOCX chapter output exceeds safety limits.", nil);
            break;
        }
        [currentHTML appendString:blockHTML];
        [currentText appendString:block[@"text"]];
        [currentText appendString:@"\n"];
    }
    if (!chapterBudgetError) flushChapter();
    if (chapterBudgetError) {
        if (error) *error = chapterBudgetError;
        return nil;
    }
    if (chapterPayloads.count == 0) {
        if (error) *error = XMReaderMakeError(XMReaderErrorInvalidDocument,
                                               @"The DOCX document contains no readable text.", nil);
        return nil;
    }

    NSURL *chapterDirectory =
        [workDirectoryURL URLByAppendingPathComponent:@"docx-chapters" isDirectory:YES];
    if (!XMReaderEnsureDirectory(chapterDirectory, error)) return nil;
    NSMutableArray<XMChapter *> *chapters = [NSMutableArray array];
    __block NSError *chapterWriteError = nil;
    [chapterPayloads enumerateObjectsUsingBlock:^(NSDictionary *payload, NSUInteger index, BOOL *stop) {
        if (progress.cancelled) {
            chapterWriteError = XMReaderMakeError(
                XMReaderErrorCancelled, @"DOCX import was cancelled.", nil);
            *stop = YES;
            return;
        }
        NSURL *chapterURL = [chapterDirectory URLByAppendingPathComponent:
            [NSString stringWithFormat:@"xmreader-chapter-%05lu.xhtml", (unsigned long)index]];
        NSError *writeError = nil;
        if (!XMReaderWriteHTML(payload[@"html"], payload[@"title"], chapterURL, &writeError) ||
            !XMReaderSanitizeHTMLAtURL(chapterURL, workDirectoryURL, &writeError)) {
            chapterWriteError = writeError ?: XMReaderMakeError(
                XMReaderErrorFileUnavailable, @"A DOCX chapter could not be written.", nil);
            *stop = YES;
            return;
        }
        [chapters addObject:[[XMChapter alloc]
            xm_initWithIdentifier:[NSString stringWithFormat:@"docx-%05lu", (unsigned long)index]
                            title:payload[@"title"]
                      contentKind:XMChapterContentKindHTML
                       contentURL:chapterURL
                     PDFPageIndex:0
          estimatedCharacterCount:[payload[@"length"] unsignedIntegerValue]
                     nestingLevel:0]];
    }];
    if (chapterWriteError || chapters.count != chapterPayloads.count) {
        if (error) *error = chapterWriteError ?: XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"DOCX chapter conversion stopped unexpectedly.", nil);
        return nil;
    }

    NSURL *coverURL = nil;
    for (NSString *name in @[@"thumbnail.jpeg", @"thumbnail.jpg", @"thumbnail.png"]) {
        NSURL *candidate = [[expandedURL URLByAppendingPathComponent:@"docProps"] URLByAppendingPathComponent:name];
        if (XMReaderFileIsSafeImageAtURL(candidate)) {
            coverURL = candidate;
            break;
        }
    }
    metadata[@"conversion"] = @"OOXML-to-HTML";
    metadata[@"tables"] = @"flattened";
    return [[XMBook alloc] xm_initWithIdentifier:identifier
                                           title:title
                                         authors:authors
                                          format:self.format
                                       sourceURL:sourceURL
                                        coverURL:coverURL
                                        chapters:chapters
                                        metadata:metadata
                                       pageCount:0];
}

@end
