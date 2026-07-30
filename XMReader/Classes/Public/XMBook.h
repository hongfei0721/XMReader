#import <Foundation/Foundation.h>
#import "XMReaderTypes.h"

@class XMChapter;

NS_ASSUME_NONNULL_BEGIN

@interface XMBook : NSObject <NSCopying, NSSecureCoding>

@property (nonatomic, copy, readonly) NSString *identifier;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSArray<NSString *> *authors;
@property (nonatomic, assign, readonly) XMDocumentFormat format;
@property (nonatomic, strong, readonly) NSURL *sourceURL;
@property (nonatomic, strong, readonly, nullable) NSURL *coverURL;
@property (nonatomic, copy, readonly) NSArray<XMChapter *> *chapters;
@property (nonatomic, copy, readonly) NSDictionary<NSString *, NSString *> *metadata;
@property (nonatomic, assign, readonly) NSUInteger pageCount;

- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
