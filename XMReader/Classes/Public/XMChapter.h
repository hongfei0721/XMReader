#import <Foundation/Foundation.h>
#import "XMReaderTypes.h"

NS_ASSUME_NONNULL_BEGIN

@interface XMChapter : NSObject <NSCopying, NSSecureCoding>

@property (nonatomic, copy, readonly) NSString *identifier;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, assign, readonly) XMChapterContentKind contentKind;
@property (nonatomic, strong, readonly, nullable) NSURL *contentURL;
@property (nonatomic, assign, readonly) NSUInteger PDFPageIndex;
@property (nonatomic, assign, readonly) NSUInteger estimatedCharacterCount;
@property (nonatomic, assign, readonly) NSUInteger nestingLevel;

- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
