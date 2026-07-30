#import "XMPDFParser.h"
#import "XMBook+Internal.h"
#import "XMChapter+Internal.h"
#import "XMReaderUtilities.h"
#import <PDFKit/PDFKit.h>

static BOOL XMPDFCollectOutline(PDFOutline *outline,
                                PDFDocument *document,
                                NSProgress *progress,
                                NSMutableArray<XMChapter *> *chapters,
                                NSError **error) {
    const NSUInteger maximumOutlineCount = 20000;
    const NSUInteger maximumOutlineDepth = 256;
    NSInteger rootChildCount = MAX((NSInteger)0, outline.numberOfChildren);
    if ((NSUInteger)rootChildCount > maximumOutlineCount) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit, @"The PDF outline contains too many entries.", nil);
        return NO;
    }
    NSMutableArray<NSDictionary *> *stack =
        [NSMutableArray arrayWithCapacity:(NSUInteger)rootChildCount];
    for (NSInteger index = rootChildCount; index > 0; index--) {
        PDFOutline *child = [outline childAtIndex:index - 1];
        if (child) [stack addObject:@{@"outline": child, @"level": @0}];
    }
    NSUInteger visitedCount = 0;
    while (stack.count > 0) {
        if (progress.cancelled) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorCancelled, @"PDF import was cancelled.", nil);
            return NO;
        }
        NSDictionary *entry = stack.lastObject;
        [stack removeLastObject];
        PDFOutline *child = entry[@"outline"];
        NSUInteger level = [entry[@"level"] unsignedIntegerValue];
        visitedCount += 1;
        if (visitedCount > maximumOutlineCount || level >= maximumOutlineDepth) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorResourceLimit, @"The PDF outline exceeds structural safety limits.", nil);
            return NO;
        }
        PDFDestination *destination = child.destination;
        if (!destination && [child.action isKindOfClass:PDFActionGoTo.class]) {
            destination = ((PDFActionGoTo *)child.action).destination;
        }
        NSUInteger pageIndex = destination.page
            ? [document indexForPage:destination.page] : NSNotFound;
        if (pageIndex != NSNotFound) {
            NSString *title = XMReaderLimitedString(child.label, 1024);
            if (title.length == 0) {
                title = [NSString stringWithFormat:@"第 %lu 页", (unsigned long)pageIndex + 1];
            }
            [chapters addObject:[[XMChapter alloc]
                xm_initWithIdentifier:[NSString stringWithFormat:@"pdf-%lu-%lu",
                                       (unsigned long)pageIndex,
                                       (unsigned long)chapters.count]
                                title:title
                          contentKind:XMChapterContentKindPDFPage
                           contentURL:nil
                         PDFPageIndex:pageIndex
              estimatedCharacterCount:0
                         nestingLevel:level]];
        }
        NSInteger childCount = MAX((NSInteger)0, child.numberOfChildren);
        if (stack.count > maximumOutlineCount - visitedCount ||
            (NSUInteger)childCount >
                maximumOutlineCount - visitedCount - stack.count) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorResourceLimit, @"The PDF outline contains too many entries.", nil);
            return NO;
        }
        for (NSInteger index = childCount; index > 0; index--) {
            PDFOutline *descendant = [child childAtIndex:index - 1];
            if (descendant) {
                [stack addObject:@{@"outline": descendant, @"level": @(level + 1)}];
            }
        }
    }
    return YES;
}

@implementation XMPDFParser

- (XMDocumentFormat)format {
    return XMDocumentFormatPDF;
}

- (XMBook *)parseDocumentAtURL:(NSURL *)sourceURL
                    identifier:(NSString *)identifier
                workDirectoryURL:(NSURL *)workDirectoryURL
                       progress:(NSProgress *)progress
                          error:(NSError **)error {
    if (progress.cancelled) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorCancelled, @"PDF import was cancelled.", nil);
        return nil;
    }
    NSError *attributesError = nil;
    NSDictionary *sourceAttributes =
        [[NSFileManager defaultManager] attributesOfItemAtPath:sourceURL.path
                                                         error:&attributesError];
    if (![sourceAttributes[NSFileType] isEqualToString:NSFileTypeRegular]) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorFileUnavailable, @"The PDF source is not a regular file.", attributesError);
        return nil;
    }
    if ([sourceAttributes fileSize] > 512ULL * 1024ULL * 1024ULL) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit, @"PDF files larger than 512 MB are rejected.", nil);
        return nil;
    }
    PDFDocument *document = [[PDFDocument alloc] initWithURL:sourceURL];
    if (!document) {
        if (error) *error = XMReaderMakeError(XMReaderErrorInvalidDocument,
                                               @"PDFKit could not open this PDF.", nil);
        return nil;
    }
    if (document.isLocked) {
        if (error) *error = XMReaderMakeError(XMReaderErrorEncryptedDocument,
                                               @"Password-protected PDF documents are not supported.", nil);
        return nil;
    }
    if (document.pageCount == 0) {
        if (error) *error = XMReaderMakeError(XMReaderErrorInvalidDocument,
                                               @"The PDF contains no pages.", nil);
        return nil;
    }
    if (document.pageCount > 100000) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit, @"The PDF contains too many pages.", nil);
        return nil;
    }
    NSDictionary *attributes = document.documentAttributes ?: @{};
    NSString *title = XMReaderLimitedString(attributes[PDFDocumentTitleAttribute], 1024);
    if (title.length == 0) {
        title = XMReaderLimitedString(
            sourceURL.lastPathComponent.stringByDeletingPathExtension ?: @"Untitled", 1024);
    }
    NSString *author = XMReaderLimitedString(attributes[PDFDocumentAuthorAttribute], 1024);
    NSMutableArray<XMChapter *> *chapters = [NSMutableArray array];
    if (document.outlineRoot &&
        !XMPDFCollectOutline(document.outlineRoot, document, progress, chapters, error)) {
        return nil;
    }
    if (chapters.count == 0) {
        [chapters addObject:[[XMChapter alloc]
            xm_initWithIdentifier:@"pdf-start"
                            title:@"正文"
                      contentKind:XMChapterContentKindPDFPage
                       contentURL:nil
                     PDFPageIndex:0
          estimatedCharacterCount:0
                     nestingLevel:0]];
    }
    NSMutableDictionary *metadata = [NSMutableDictionary dictionary];
    NSString *subject = XMReaderLimitedString(attributes[PDFDocumentSubjectAttribute], 4096);
    NSString *creator = XMReaderLimitedString(attributes[PDFDocumentCreatorAttribute], 1024);
    if (subject.length > 0) metadata[@"subject"] = subject;
    if (creator.length > 0) metadata[@"creator"] = creator;
    return [[XMBook alloc] xm_initWithIdentifier:identifier
                                           title:title
                                         authors:author.length > 0 ? @[author] : @[]
                                          format:self.format
                                       sourceURL:sourceURL
                                        coverURL:nil
                                        chapters:chapters
                                        metadata:metadata
                                       pageCount:document.pageCount];
}

@end
