#import <UIKit/UIKit.h>

@class XMChapter;
@class XMReaderConfiguration;

NS_ASSUME_NONNULL_BEGIN

@interface XMTOCViewController : UITableViewController
- (instancetype)initWithChapters:(NSArray<XMChapter *> *)chapters
                    selectedIndex:(NSUInteger)selectedIndex
                    configuration:(XMReaderConfiguration *)configuration
                        selection:(void (^)(NSUInteger index))selection;
@end

NS_ASSUME_NONNULL_END
