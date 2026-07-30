#import <UIKit/UIKit.h>
#import "XMReaderTypes.h"

NS_ASSUME_NONNULL_BEGIN

@interface XMReaderConfiguration : NSObject <NSCopying>

@property (nonatomic, copy) NSString *fontName;
@property (nonatomic, assign) CGFloat fontSize;
@property (nonatomic, assign) CGFloat lineHeightMultiple;
@property (nonatomic, assign) UIEdgeInsets contentInsets;
@property (nonatomic, assign) XMReaderTheme theme;
@property (nonatomic, assign) BOOL remembersPosition;

@property (nonatomic, strong, readonly) UIColor *backgroundColor;
@property (nonatomic, strong, readonly) UIColor *textColor;
@property (nonatomic, strong, readonly) UIColor *secondaryTextColor;

+ (instancetype)defaultConfiguration;

@end

NS_ASSUME_NONNULL_END
