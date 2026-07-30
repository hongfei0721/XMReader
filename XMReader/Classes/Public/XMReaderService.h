#import <Foundation/Foundation.h>

@class XMBook;

NS_ASSUME_NONNULL_BEGIN

typedef void (^XMReaderOpenCompletion)(XMBook * _Nullable book, NSError * _Nullable error);

@interface XMReaderService : NSObject

+ (instancetype)sharedService;
- (BOOL)supportsURL:(NSURL *)URL;
- (NSProgress *)openDocumentAtURL:(NSURL *)URL
                       completion:(XMReaderOpenCompletion _Nullable)completion;
- (void)clearPreparedDocumentCacheWithCompletion:(void (^ _Nullable)(NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
