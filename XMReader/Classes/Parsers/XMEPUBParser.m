#import "XMEPUBParser.h"
#import "XMArchiveExtractor.h"
#import "XMBook+Internal.h"
#import "XMChapter+Internal.h"
#import "XMReaderUtilities.h"
#import "XMXMLNode.h"
#import <DTFoundation/DTHTMLParser.h>

static NSURL *XMEPUBResolvedURL(NSURL *rootURL, NSURL *baseDirectoryURL, NSString *reference) {
    NSString *withoutFragment = [[reference componentsSeparatedByString:@"#"] firstObject];
    if (withoutFragment.length == 0) return nil;
    NSURL *candidate = [NSURL URLWithString:withoutFragment relativeToURL:baseDirectoryURL].absoluteURL.URLByStandardizingPath;
    NSURL *root = rootURL.URLByStandardizingPath;
    NSString *rootPrefix = [root.path stringByAppendingString:@"/"];
    if (!candidate.isFileURL || (![candidate.path hasPrefix:rootPrefix] && ![candidate.path isEqualToString:root.path])) {
        return nil;
    }
    return candidate;
}

static BOOL XMEPUBTokenListContains(NSString *list, NSString *token) {
    NSArray<NSString *> *tokens = [list.lowercaseString
        componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [tokens containsObject:token.lowercaseString];
}

@interface XMEPUBNavCollector : NSObject <DTHTMLParserDelegate>
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *titlesByReference;
@property (nonatomic, copy) NSString *currentReference;
@property (nonatomic, strong) NSMutableString *currentTitle;
@property (nonatomic, assign) NSUInteger depth;
@property (nonatomic, assign) NSUInteger TOCNavigationDepth;
@end

@implementation XMEPUBNavCollector
- (instancetype)init {
    self = [super init];
    if (self) {
        _titlesByReference = [NSMutableDictionary dictionary];
        _currentTitle = [NSMutableString string];
    }
    return self;
}
- (void)parser:(DTHTMLParser *)parser
didStartElement:(NSString *)elementName
    attributes:(NSDictionary *)attributeDict {
    self.depth += 1;
    NSString *element = elementName.lowercaseString;
    if ([element isEqualToString:@"nav"]) {
        NSString *type = attributeDict[@"epub:type"] ?: attributeDict[@"type"];
        NSString *role = attributeDict[@"role"];
        if (XMEPUBTokenListContains(type, @"toc") ||
            [role.lowercaseString isEqualToString:@"doc-toc"]) {
            self.TOCNavigationDepth = self.depth;
        }
    }
    if (self.TOCNavigationDepth > 0 && [element isEqualToString:@"a"] &&
        [attributeDict[@"href"] length] > 0) {
        self.currentReference = attributeDict[@"href"];
        [self.currentTitle setString:@""];
    }
}
- (void)parser:(DTHTMLParser *)parser foundCharacters:(NSString *)string {
    if (self.currentReference) [self.currentTitle appendString:string];
}
- (void)parser:(DTHTMLParser *)parser didEndElement:(NSString *)elementName {
    NSString *element = elementName.lowercaseString;
    if ([element isEqualToString:@"a"] && self.currentReference) {
        NSString *title = [self.currentTitle
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (title.length > 0) self.titlesByReference[self.currentReference] = title;
        self.currentReference = nil;
    }
    if (self.depth == self.TOCNavigationDepth) self.TOCNavigationDepth = 0;
    if (self.depth > 0) self.depth -= 1;
}
@end

@implementation XMEPUBParser

- (XMDocumentFormat)format {
    return XMDocumentFormatEPUB;
}

- (XMBook *)parseDocumentAtURL:(NSURL *)sourceURL
                    identifier:(NSString *)identifier
                workDirectoryURL:(NSURL *)workDirectoryURL
                       progress:(NSProgress *)progress
                          error:(NSError **)error {
    NSURL *expandedURL = [workDirectoryURL URLByAppendingPathComponent:@"epub" isDirectory:YES];
    if (!XMReaderEnsureDirectory(expandedURL, error)) return nil;
    XMArchiveLimits *limits = XMArchiveLimits.defaultLimits;
    if (![XMArchiveExtractor extractArchiveAtURL:sourceURL
                                  toDirectoryURL:expandedURL
                                          limits:limits
                                        progress:progress
                                           error:error]) {
        return nil;
    }

    NSURL *encryptionURL = [expandedURL URLByAppendingPathComponent:@"META-INF/encryption.xml"];
    NSData *encryptionData = [NSData dataWithContentsOfURL:encryptionURL];
    if (encryptionData.length > 0) {
        XMXMLDocument *encryption = [XMXMLDocument documentWithData:encryptionData error:error];
        if (!encryption) return nil;
        NSSet *fontAlgorithms = [NSSet setWithObjects:
            @"http://www.idpf.org/2008/embedding",
            @"http://ns.adobe.com/pdf/enc#RC", nil];
        for (XMXMLNode *method in [encryption.root descendantsNamed:@"encryptionmethod"]) {
            NSString *algorithm = method.attributes[@"algorithm"];
            if (algorithm.length > 0 && ![fontAlgorithms containsObject:algorithm]) {
                if (error) {
                    *error = XMReaderMakeError(XMReaderErrorEncryptedDocument,
                                               @"Encrypted EPUB content is not supported.", nil);
                }
                return nil;
            }
        }
    }

    NSURL *containerURL = [expandedURL URLByAppendingPathComponent:@"META-INF/container.xml"];
    NSData *containerData = [NSData dataWithContentsOfURL:containerURL options:0 error:error];
    if (!containerData) return nil;
    XMXMLDocument *container = [XMXMLDocument documentWithData:containerData error:error];
    XMXMLNode *rootFile = [[container.root descendantsNamed:@"rootfile"] firstObject];
    NSString *packagePath = rootFile.attributes[@"full-path"] ?: rootFile.attributes[@"fullpath"];
    NSURL *packageURL = XMReaderSafeChildURL(expandedURL, packagePath);
    if (!packageURL) {
        if (error) *error = XMReaderMakeError(XMReaderErrorInvalidDocument,
                                               @"EPUB container.xml has no valid package path.", nil);
        return nil;
    }
    NSData *packageData = [NSData dataWithContentsOfURL:packageURL options:0 error:error];
    if (!packageData) return nil;
    XMXMLDocument *package = [XMXMLDocument documentWithData:packageData error:error];
    if (!package) return nil;

    XMXMLNode *metadataNode = [[package.root descendantsNamed:@"metadata"] firstObject];
    NSString *title = [[metadataNode descendantsNamed:@"title"] firstObject].text;
    if (title.length == 0) title = sourceURL.lastPathComponent.stringByDeletingPathExtension ?: @"Untitled";
    NSMutableArray<NSString *> *authors = [NSMutableArray array];
    for (XMXMLNode *creator in [metadataNode descendantsNamed:@"creator"]) {
        if (creator.text.length > 0) [authors addObject:creator.text];
    }
    NSString *language = [[metadataNode descendantsNamed:@"language"] firstObject].text;
    NSString *publisher = [[metadataNode descendantsNamed:@"publisher"] firstObject].text;

    NSMutableDictionary<NSString *, NSDictionary *> *manifest = [NSMutableDictionary dictionary];
    for (XMXMLNode *item in [package.root descendantsNamed:@"item"]) {
        NSString *itemID = item.attributes[@"id"];
        NSString *href = item.attributes[@"href"];
        if (itemID.length > 0 && href.length > 0) {
            manifest[itemID] = @{
                @"href": href,
                @"mediaType": item.attributes[@"media-type"] ?: item.attributes[@"mediatype"] ?: @"",
                @"properties": item.attributes[@"properties"] ?: @""
            };
        }
    }

    NSURL *packageDirectory = packageURL.URLByDeletingLastPathComponent;
    NSMutableDictionary<NSString *, NSString *> *titlesByPath = [NSMutableDictionary dictionary];
    NSDictionary *navItem = nil;
    for (NSDictionary *item in manifest.allValues) {
        if (XMEPUBTokenListContains(item[@"properties"], @"nav")) {
            navItem = item;
            break;
        }
    }
    if (navItem) {
        NSURL *navURL = XMEPUBResolvedURL(expandedURL, packageDirectory, navItem[@"href"]);
        NSData *navData = navURL ? [NSData dataWithContentsOfURL:navURL] : nil;
        if (navData.length > 0) {
            XMEPUBNavCollector *collector = [[XMEPUBNavCollector alloc] init];
            DTHTMLParser *navParser =
                [[DTHTMLParser alloc] initWithData:navData encoding:0];
            navParser.delegate = collector;
            [navParser parse];
            [collector.titlesByReference enumerateKeysAndObjectsUsingBlock:
                ^(NSString *reference, NSString *navTitle, BOOL *stop) {
                    NSURL *target = XMEPUBResolvedURL(
                        expandedURL, navURL.URLByDeletingLastPathComponent, reference);
                    if (target.path) titlesByPath[target.path] = navTitle;
                }];
        }
    }

    NSString *tocID = [[[package.root descendantsNamed:@"spine"] firstObject] attributes][@"toc"];
    NSDictionary *ncxItem = tocID ? manifest[tocID] : nil;
    if (!ncxItem) {
        for (NSDictionary *item in manifest.allValues) {
            if ([item[@"mediaType"] isEqualToString:@"application/x-dtbncx+xml"]) {
                ncxItem = item;
                break;
            }
        }
    }
    if (ncxItem) {
        NSURL *ncxURL = XMEPUBResolvedURL(expandedURL, packageDirectory, ncxItem[@"href"]);
        NSData *ncxData = ncxURL ? [NSData dataWithContentsOfURL:ncxURL] : nil;
        XMXMLDocument *ncx = [XMXMLDocument documentWithData:ncxData error:nil];
        for (XMXMLNode *navPoint in [ncx.root descendantsNamed:@"navpoint"]) {
            XMXMLNode *content = [[navPoint descendantsNamed:@"content"] firstObject];
            XMXMLNode *label = [[navPoint descendantsNamed:@"text"] firstObject];
            NSURL *target = XMEPUBResolvedURL(expandedURL, ncxURL.URLByDeletingLastPathComponent,
                                             content.attributes[@"src"]);
            if (target.path.length > 0 && label.text.length > 0) {
                titlesByPath[target.path] = label.text;
            }
        }
    }

    NSMutableArray<NSString *> *spineIDs = [NSMutableArray array];
    XMXMLNode *spine = [[package.root descendantsNamed:@"spine"] firstObject];
    for (XMXMLNode *itemRef in [spine childrenNamed:@"itemref"]) {
        NSString *idRef = itemRef.attributes[@"idref"];
        if (idRef.length > 0 && ![itemRef.attributes[@"linear"] isEqualToString:@"no"]) {
            [spineIDs addObject:idRef];
        }
    }
    if (spineIDs.count == 0) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"The EPUB package contains no linear spine.", nil);
        return nil;
    }

    NSMutableArray<XMChapter *> *chapters = [NSMutableArray array];
    __block NSError *chapterError = nil;
    [spineIDs enumerateObjectsUsingBlock:^(NSString *itemID, NSUInteger index, BOOL *stop) {
        NSDictionary *item = manifest[itemID];
        NSString *mediaType = [item[@"mediaType"] lowercaseString];
        if (!item || ![mediaType containsString:@"html"]) {
            chapterError = XMReaderMakeError(
                XMReaderErrorInvalidDocument, @"An EPUB spine item is missing or is not HTML.", nil);
            *stop = YES;
            return;
        }
        NSURL *contentURL = XMEPUBResolvedURL(expandedURL, packageDirectory, item[@"href"]);
        if (!contentURL || ![[NSFileManager defaultManager] fileExistsAtPath:contentURL.path]) {
            chapterError = XMReaderMakeError(
                XMReaderErrorInvalidDocument, @"An EPUB spine resource is missing.", nil);
            *stop = YES;
            return;
        }
        if (!XMReaderSanitizeHTMLAtURL(contentURL, expandedURL, &chapterError)) {
            *stop = YES;
            return;
        }
        NSData *contentData = [NSData dataWithContentsOfURL:contentURL options:NSDataReadingMappedIfSafe error:nil];
        NSString *chapterTitle = titlesByPath[contentURL.path];
        if (chapterTitle.length == 0) chapterTitle = XMReaderFirstHTMLHeading(contentData);
        if (chapterTitle.length == 0) {
            chapterTitle = [NSString stringWithFormat:@"第 %lu 章", (unsigned long)index + 1];
        }
        XMChapter *chapter = [[XMChapter alloc]
            xm_initWithIdentifier:itemID
                            title:chapterTitle
                      contentKind:XMChapterContentKindHTML
                       contentURL:contentURL
                     PDFPageIndex:0
          estimatedCharacterCount:contentData.length
                     nestingLevel:0];
        [chapters addObject:chapter];
    }];
    if (chapterError) {
        if (error) *error = chapterError;
        return nil;
    }
    if (chapters.count == 0) {
        if (error) *error = XMReaderMakeError(XMReaderErrorInvalidDocument,
                                               @"The EPUB spine contains no readable chapters.", nil);
        return nil;
    }

    NSURL *coverURL = nil;
    NSString *coverID = nil;
    for (XMXMLNode *meta in [metadataNode descendantsNamed:@"meta"]) {
        if ([meta.attributes[@"name"].lowercaseString isEqualToString:@"cover"]) {
            coverID = meta.attributes[@"content"];
        }
    }
    for (NSString *itemID in manifest) {
        NSDictionary *item = manifest[itemID];
        if (XMEPUBTokenListContains(item[@"properties"], @"cover-image") ||
            [itemID isEqualToString:coverID]) {
            NSURL *candidate = XMEPUBResolvedURL(expandedURL, packageDirectory, item[@"href"]);
            if ([[NSFileManager defaultManager] fileExistsAtPath:candidate.path]) coverURL = candidate;
            break;
        }
    }
    NSMutableDictionary *bookMetadata = [NSMutableDictionary dictionary];
    if (language.length > 0) bookMetadata[@"language"] = language;
    if (publisher.length > 0) bookMetadata[@"publisher"] = publisher;
    bookMetadata[@"packagePath"] = packagePath;

    return [[XMBook alloc] xm_initWithIdentifier:identifier
                                           title:title
                                         authors:authors
                                          format:self.format
                                       sourceURL:sourceURL
                                        coverURL:coverURL
                                        chapters:chapters
                                        metadata:bookMetadata
                                       pageCount:0];
}

@end
