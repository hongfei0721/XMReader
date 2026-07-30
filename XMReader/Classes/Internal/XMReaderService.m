#import "XMReaderService.h"
#import "XMBook.h"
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
            NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:URL.path error:&error];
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
            progress.totalUnitCount = MAX((int64_t)fileSize * 2, 1000);
            NSString *identifier = attributes ? XMReaderSHA256ForFile(URL, progress, &error) : nil;
            if (!identifier || progress.cancelled) {
                if (securityScope) [URL stopAccessingSecurityScopedResource];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (completion) completion(nil, error ?: XMReaderMakeError(
                        XMReaderErrorCancelled, @"Document import was cancelled.", nil));
                });
                return;
            }

            NSURL *documentDirectory = [[self cacheRootURL] URLByAppendingPathComponent:identifier
                                                                            isDirectory:YES];
            NSURL *archiveURL = [documentDirectory URLByAppendingPathComponent:@"book.archive"];
            NSData *archiveData = [NSData dataWithContentsOfURL:archiveURL];
            XMBook *cachedBook = archiveData
                ? [NSKeyedUnarchiver unarchivedObjectOfClass:XMBook.class fromData:archiveData error:nil]
                : nil;
            if (cachedBook && [[NSFileManager defaultManager] fileExistsAtPath:cachedBook.sourceURL.path]) {
                if (securityScope) [URL stopAccessingSecurityScopedResource];
                progress.completedUnitCount = progress.totalUnitCount;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (completion) completion(cachedBook, nil);
                });
                return;
            }

            if (!XMReaderEnsureDirectory(documentDirectory, &error)) {
                if (securityScope) [URL stopAccessingSecurityScopedResource];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (completion) completion(nil, error);
                });
                return;
            }
            NSURL *stagedURL = [documentDirectory URLByAppendingPathComponent:
                [@"source." stringByAppendingString:extension]];
            [[NSFileManager defaultManager] removeItemAtURL:stagedURL error:nil];
            if (![[NSFileManager defaultManager] copyItemAtURL:URL toURL:stagedURL error:&error]) {
                if (securityScope) [URL stopAccessingSecurityScopedResource];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (completion) completion(nil, error);
                });
                return;
            }
            if (securityScope) [URL stopAccessingSecurityScopedResource];
            progress.completedUnitCount += (int64_t)fileSize;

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
