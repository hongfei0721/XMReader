#import "XMChapter.h"

NS_ASSUME_NONNULL_BEGIN

@interface XMChapter (Internal)

- (instancetype)xm_initWithIdentifier:(NSString *)identifier
                                title:(NSString *)title
                          contentKind:(XMChapterContentKind)contentKind
                           contentURL:(nullable NSURL *)contentURL
                         PDFPageIndex:(NSUInteger)PDFPageIndex
              estimatedCharacterCount:(NSUInteger)estimatedCharacterCount
                         nestingLevel:(NSUInteger)nestingLevel;

@end

NS_ASSUME_NONNULL_END
