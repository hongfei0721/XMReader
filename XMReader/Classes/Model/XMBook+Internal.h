#import "XMBook.h"

@class XMChapter;

NS_ASSUME_NONNULL_BEGIN

@interface XMBook (Internal)

- (instancetype)xm_initWithIdentifier:(NSString *)identifier
                                title:(NSString *)title
                              authors:(NSArray<NSString *> *)authors
                               format:(XMDocumentFormat)format
                            sourceURL:(NSURL *)sourceURL
                             coverURL:(nullable NSURL *)coverURL
                             chapters:(NSArray<XMChapter *> *)chapters
                             metadata:(NSDictionary<NSString *, NSString *> *)metadata
                            pageCount:(NSUInteger)pageCount
    __attribute__((objc_method_family(init)));

@end

NS_ASSUME_NONNULL_END
