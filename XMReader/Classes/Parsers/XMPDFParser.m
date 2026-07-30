#import "XMPDFParser.h"
#import "XMBook+Internal.h"
#import "XMChapter+Internal.h"
#import "XMReaderUtilities.h"
#import <PDFKit/PDFKit.h>

static void XMPDFCollectOutline(PDFOutline *outline,
                                PDFDocument *document,
                                NSUInteger level,
                                NSMutableArray<XMChapter *> *chapters) {
    for (NSUInteger index = 0; index < outline.numberOfChildren; index++) {
        PDFOutline *child = [outline childAtIndex:index];
        PDFDestination *destination = child.destination;
        if (!destination && [child.action isKindOfClass:PDFActionGoTo.class]) {
            destination = ((PDFActionGoTo *)child.action).destination;
        }
        NSInteger pageIndex = destination.page ? [document indexForPage:destination.page] : NSNotFound;
        if (pageIndex != NSNotFound) {
            NSString *title = child.label.length > 0 ? child.label :
                [NSString stringWithFormat:@"第 %ld 页", (long)pageIndex + 1];
            [chapters addObject:[[XMChapter alloc]
                xm_initWithIdentifier:[NSString stringWithFormat:@"pdf-%ld-%lu",
                                       (long)pageIndex, (unsigned long)chapters.count]
                                title:title
                          contentKind:XMChapterContentKindPDFPage
                           contentURL:nil
                         PDFPageIndex:(NSUInteger)pageIndex
              estimatedCharacterCount:0
                         nestingLevel:level]];
        }
        XMPDFCollectOutline(child, document, level + 1, chapters);
    }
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
    NSDictionary *attributes = document.documentAttributes ?: @{};
    NSString *title = attributes[PDFDocumentTitleAttribute];
    if (title.length == 0) title = sourceURL.lastPathComponent.stringByDeletingPathExtension ?: @"Untitled";
    NSString *author = attributes[PDFDocumentAuthorAttribute];
    NSMutableArray<XMChapter *> *chapters = [NSMutableArray array];
    if (document.outlineRoot) {
        XMPDFCollectOutline(document.outlineRoot, document, 0, chapters);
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
    NSString *subject = attributes[PDFDocumentSubjectAttribute];
    NSString *creator = attributes[PDFDocumentCreatorAttribute];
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
