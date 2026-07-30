#import <UIKit/UIKit.h>

@class DTCoreTextLayoutFrame;
@class XMReaderConfiguration;

NS_ASSUME_NONNULL_BEGIN

@interface XMTextPageViewController : UIViewController
@property (nonatomic, assign, readonly) NSUInteger chapterIndex;
@property (nonatomic, assign, readonly) NSUInteger pageIndex;
@property (nonatomic, assign, readonly) NSRange characterRange;

- (instancetype)initWithLayoutFrame:(DTCoreTextLayoutFrame *)layoutFrame
                     chapterIndex:(NSUInteger)chapterIndex
                        pageIndex:(NSUInteger)pageIndex
                   characterRange:(NSRange)characterRange
                    configuration:(XMReaderConfiguration *)configuration;
@end

NS_ASSUME_NONNULL_END
