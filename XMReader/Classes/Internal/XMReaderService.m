#import "XMReaderService.h"
#import "XMBook.h"
#import "XMChapter.h"
#import "XMDocumentParser.h"
#import "XMDOCXParser.h"
#import "XMEPUBParser.h"
#import "XMPDFParser.h"
#import "XMTXTParser.h"
#import "XMReaderUtilities.h"
#if XMREADER_HAS_MOBI
#import "XMMOBIParser.h"
#endif

@interface XMReaderService ()
@property (nonatomic, strong) dispatch_queue_t importQueue;
@end

@implementation XMReaderService

static unsigned long long XMReaderMaximumSourceBytes(NSString *extension) {
    if ([extension isEqualToString:@"txt"] ||
        [extension isEqualToString:@"mobi"] ||
        [extension isEqualToString:@"azw3"]) {
        return 64ULL * 1024ULL * 1024ULL;
    }
    if ([extension isEqualToString:@"epub"] || [extension isEqualToString:@"docx"]) {
        return 256ULL * 1024ULL * 1024ULL;
    }
    if ([extension isEqualToString:@"pdf"]) return 512ULL * 1024ULL * 1024ULL;
    return 0;
}

static BOOL XMReaderURLIsRegularFileInsideDirectory(NSURL *URL, NSURL *directoryURL) {
    if (!URL.isFileURL || !directoryURL.isFileURL) return NO;
    NSURL *directory = directoryURL.URLByStandardizingPath.URLByResolvingSymlinksInPath;
    NSURL *candidate = URL.URLByStandardizingPath.URLByResolvingSymlinksInPath;
    NSString *prefix = [directory.path stringByAppendingString:@"/"];
    if (![candidate.path hasPrefix:prefix]) return NO;
    NSDictionary *attributes =
        [[NSFileManager defaultManager] attributesOfItemAtPath:candidate.path error:nil];
    return [attributes[NSFileType] isEqualToString:NSFileTypeRegular];
}

static BOOL XMReaderCachedBookIsValid(XMBook *book,
                                      NSString *identifier,
                                      NSURL *expectedSourceURL,
                                      NSURL *documentDirectory) {
    if (![book isKindOfClass:XMBook.class] ||
        ![book.identifier isEqualToString:identifier] ||
        book.title.length == 0 || book.title.length > 1024 ||
        book.format < XMDocumentFormatEPUB || book.format > XMDocumentFormatAZW3 ||
        !XMReaderURLIsRegularFileInsideDirectory(book.sourceURL, documentDirectory)) {
        return NO;
    }
    NSString *sourcePath =
        book.sourceURL.URLByStandardizingPath.URLByResolvingSymlinksInPath.path;
    NSString *expectedPath =
        expectedSourceURL.URLByStandardizingPath.URLByResolvingSymlinksInPath.path;
    if (![sourcePath isEqualToString:expectedPath] || book.authors.count > 256 ||
        book.metadata.count > 256) {
        return NO;
    }
    for (NSString *author in book.authors) {
        if (![author isKindOfClass:NSString.class] || author.length > 1024) return NO;
    }
    for (NSString *key in book.metadata) {
        NSString *value = book.metadata[key];
        if (![key isKindOfClass:NSString.class] ||
            ![value isKindOfClass:NSString.class] ||
            key.length == 0 || key.length > 256 || value.length > 8192) {
            return NO;
        }
    }
    if (book.coverURL &&
        (!XMReaderURLIsRegularFileInsideDirectory(book.coverURL, documentDirectory) ||
         !XMReaderFileIsSafeImageAtURL(book.coverURL))) {
        return NO;
    }

    BOOL PDF = book.format == XMDocumentFormatPDF;
    NSUInteger maximumChapterCount = PDF ? 20000 : 4096;
    if (book.chapters.count == 0 || book.chapters.count > maximumChapterCount ||
        (PDF && (book.pageCount == 0 || book.pageCount > 100000)) ||
        (!PDF && book.pageCount != 0)) {
        return NO;
    }
    for (XMChapter *chapter in book.chapters) {
        if (![chapter isKindOfClass:XMChapter.class] ||
            chapter.identifier.length == 0 || chapter.identifier.length > 1024 ||
            chapter.title.length == 0 || chapter.title.length > 1024 ||
            chapter.nestingLevel >= 256) {
            return NO;
        }
        if (PDF) {
            if (chapter.contentKind != XMChapterContentKindPDFPage ||
                chapter.contentURL || chapter.PDFPageIndex >= book.pageCount) {
                return NO;
            }
        } else {
            if (chapter.contentKind != XMChapterContentKindHTML ||
                !XMReaderURLIsRegularFileInsideDirectory(
                    chapter.contentURL, documentDirectory) ||
                chapter.estimatedCharacterCount > 32 * 1024 * 1024) {
                return NO;
            }
            NSDictionary *attributes = [[NSFileManager defaultManager]
                attributesOfItemAtPath:chapter.contentURL.path error:nil];
            if ([attributes fileSize] > 32 * 1024 * 1024) return NO;
        }
    }
    return YES;
}

+ (instancetype)sharedService {
    static XMReaderService *service;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        service = [[self alloc] initPrivate];
    });
    return service;
}

- (instancetype)initPrivate {
    self = [super init];
    if (self) {
        _importQueue = dispatch_queue_create("com.hongfei.XMReader.import", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (instancetype)init {
    return [XMReaderService sharedService];
}

- (NSURL *)cacheRootURL {
    NSURL *caches = [[NSFileManager defaultManager] URLsForDirectory:NSCachesDirectory
                                                           inDomains:NSUserDomainMask].firstObject;
    return [caches URLByAppendingPathComponent:@"com.hongfei.XMReader/Documents" isDirectory:YES];
}

- (BOOL)supportsURL:(NSURL *)URL {
    static NSSet<NSString *> *extensions;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        extensions = [NSSet setWithObjects:@"epub", @"txt", @"docx", @"pdf", @"mobi", @"azw3", nil];
    });
    return URL.isFileURL && [extensions containsObject:URL.pathExtension.lowercaseString];
}

- (id<XMDocumentParser>)parserForExtension:(NSString *)extension error:(NSError **)error {
    if ([extension isEqualToString:@"epub"]) return [[XMEPUBParser alloc] init];
    if ([extension isEqualToString:@"txt"]) return [[XMTXTParser alloc] init];
    if ([extension isEqualToString:@"docx"]) return [[XMDOCXParser alloc] init];
    if ([extension isEqualToString:@"pdf"]) return [[XMPDFParser alloc] init];
    if ([extension isEqualToString:@"mobi"] || [extension isEqualToString:@"azw3"]) {
#if XMREADER_HAS_MOBI
        return [[XMMOBIParser alloc] init];
#else
        Class parserClass = NSClassFromString(@"XMMOBIParser");
        if (parserClass) return [[parserClass alloc] init];
        if (error) {
            *error = XMReaderMakeError(XMReaderErrorUnsupportedFormat,
                                       @"MOBI/AZW3 requires the XMReader/MOBI subspec.", nil);
        }
        return nil;
#endif
    }
    if (error) *error = XMReaderMakeError(XMReaderErrorUnsupportedFormat,
                                           @"XMReader does not support this file extension.", nil);
    return nil;
}

- (NSProgress *)openDocumentAtURL:(NSURL *)URL completion:(XMReaderOpenCompletion)completion {
    NSProgress *progress = [NSProgress progressWithTotalUnitCount:1000];
    if (![self supportsURL:URL]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(nil, XMReaderMakeError(XMReaderErrorUnsupportedFormat,
                                                               @"Supported formats are EPUB, TXT, DOCX, PDF, MOBI and AZW3.",
                                                               nil));
        });
        return progress;
    }
    dispatch_async(self.importQueue, ^{
        @autoreleasepool {
            NSError *error = nil;
            BOOL securityScope = [URL startAccessingSecurityScopedResource];
            NSDictionary *attributes =
                [[NSFileManager defaultManager] attributesOfItemAtPath:URL.path error:&error];
            unsigned long long fileSize = [attributes fileSize];
            NSString *extension = URL.pathExtension.lowercaseString;
            unsigned long long maximumSourceBytes = XMReaderMaximumSourceBytes(extension);
            if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular] ||
                maximumSourceBytes == 0 || fileSize > maximumSourceBytes) {
                if (securityScope) [URL stopAccessingSecurityScopedResource];
                NSError *validationError = attributes && fileSize > maximumSourceBytes
                    ? XMReaderMakeError(
                        XMReaderErrorResourceLimit, @"The document exceeds its input-size limit.", nil)
                    : XMReaderMakeError(
                        XMReaderErrorFileUnavailable, @"The document is not a readable regular file.", error);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (completion) completion(nil, validationError);
                });
                return;
            }

            NSURL *cacheRootURL = [self cacheRootURL];
            if (!XMReaderEnsureDirectory(cacheRootURL, &error)) {
                if (securityScope) [URL stopAccessingSecurityScopedResource];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (completion) completion(nil, error);
                });
                return;
            }
            NSURL *incomingDirectory = [[cacheRootURL
                URLByAppendingPathComponent:@"Incoming" isDirectory:YES]
                URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
            NSURL *incomingURL = [incomingDirectory URLByAppendingPathComponent:
                [@"source." stringByAppendingString:extension]];
            progress.totalUnitCount = MAX((int64_t)fileSize * 2, 1000);
            NSString *identifier = XMReaderCopyFileAndSHA256(
                URL, incomingURL, maximumSourceBytes, progress, &error);
            if (securityScope) [URL stopAccessingSecurityScopedResource];
            if (!identifier || progress.cancelled) {
                [[NSFileManager defaultManager] removeItemAtURL:incomingDirectory error:nil];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (completion) completion(nil, error ?: XMReaderMakeError(
                        XMReaderErrorCancelled, @"Document import was cancelled.", nil));
                });
                return;
            }

            NSURL *documentDirectory = [cacheRootURL URLByAppendingPathComponent:identifier
                                                                      isDirectory:YES];
            NSURL *stagedURL = [documentDirectory URLByAppendingPathComponent:
                [@"source." stringByAppendingString:extension]];
            // The archive filename is the cache schema. Bump it whenever prepared
            // content or secure-decoding expectations change.
            NSURL *archiveURL = [documentDirectory URLByAppendingPathComponent:@"book-v2.archive"];
            NSDictionary *archiveAttributes = [[NSFileManager defaultManager]
                attributesOfItemAtPath:archiveURL.path error:nil];
            NSData *archiveData =
                [archiveAttributes[NSFileType] isEqualToString:NSFileTypeRegular] &&
                [archiveAttributes fileSize] <= 32 * 1024 * 1024
                    ? [NSData dataWithContentsOfURL:archiveURL
                                           options:NSDataReadingMappedIfSafe
                                             error:nil]
                    : nil;
            XMBook *cachedBook = nil;
            @try {
                cachedBook = archiveData
                    ? [NSKeyedUnarchiver unarchivedObjectOfClass:XMBook.class
                                                        fromData:archiveData
                                                           error:nil] : nil;
            } @catch (__unused NSException *exception) {
                cachedBook = nil;
            }
            if (XMReaderCachedBookIsValid(
                    cachedBook, identifier, stagedURL, documentDirectory)) {
                [[NSFileManager defaultManager] removeItemAtURL:incomingDirectory error:nil];
                progress.completedUnitCount = progress.totalUnitCount;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (completion) completion(cachedBook, nil);
                });
                return;
            }

            if ([[NSFileManager defaultManager] fileExistsAtPath:documentDirectory.path] &&
                ![[NSFileManager defaultManager] removeItemAtURL:documentDirectory error:&error]) {
                [[NSFileManager defaultManager] removeItemAtURL:incomingDirectory error:nil];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (completion) completion(nil, error);
                });
                return;
            }
            if (!XMReaderEnsureDirectory(documentDirectory, &error)) {
                [[NSFileManager defaultManager] removeItemAtURL:incomingDirectory error:nil];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (completion) completion(nil, error);
                });
                return;
            }
            if (![[NSFileManager defaultManager] moveItemAtURL:incomingURL
                                                          toURL:stagedURL
                                                         error:&error]) {
                [[NSFileManager defaultManager] removeItemAtURL:incomingDirectory error:nil];
                [[NSFileManager defaultManager] removeItemAtURL:documentDirectory error:nil];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (completion) completion(nil, error);
                });
                return;
            }
            [[NSFileManager defaultManager] removeItemAtURL:incomingDirectory error:nil];

            id<XMDocumentParser> parser = [self parserForExtension:extension error:&error];
            XMBook *book = parser ? [parser parseDocumentAtURL:stagedURL
                                                    identifier:identifier
                                                workDirectoryURL:documentDirectory
                                                       progress:progress
                                                          error:&error] : nil;
            if (book) {
                NSError *cacheError = nil;
                NSData *bookData = [NSKeyedArchiver archivedDataWithRootObject:book
                                                        requiringSecureCoding:YES
                                                                        error:&cacheError];
                if (bookData) {
                    [bookData writeToURL:archiveURL options:NSDataWritingAtomic error:&cacheError];
                }
                error = nil;
            }
            if (!book) {
                [[NSFileManager defaultManager] removeItemAtURL:documentDirectory error:nil];
            }
            progress.completedUnitCount = progress.totalUnitCount;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(book, error);
            });
        }
    });
    return progress;
}

- (void)clearPreparedDocumentCacheWithCompletion:(void (^)(NSError *))completion {
    dispatch_async(self.importQueue, ^{
        NSError *error = nil;
        NSURL *rootURL = [self cacheRootURL];
        if ([[NSFileManager defaultManager] fileExistsAtPath:rootURL.path]) {
            [[NSFileManager defaultManager] removeItemAtURL:rootURL error:&error];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(error);
        });
    });
}

@end
