#import <Foundation/Foundation.h>

@class XMReadingPosition;

NS_ASSUME_NONNULL_BEGIN

@interface XMReadingProgressStore : NSObject
+ (nullable XMReadingPosition *)positionForBookIdentifier:(NSString *)bookIdentifier;
+ (void)savePosition:(XMReadingPosition *)position;
@end

NS_ASSUME_NONNULL_END
