#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface XMReadingPosition : NSObject <NSCopying, NSSecureCoding>

@property (nonatomic, copy, readonly) NSString *bookIdentifier;
@property (nonatomic, assign, readonly) NSUInteger chapterIndex;
@property (nonatomic, assign, readonly) NSUInteger characterLocation;
@property (nonatomic, assign, readonly) NSUInteger PDFPageIndex;

- (instancetype)initWithBookIdentifier:(NSString *)bookIdentifier
                          chapterIndex:(NSUInteger)chapterIndex
                     characterLocation:(NSUInteger)characterLocation
                          PDFPageIndex:(NSUInteger)PDFPageIndex NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
