#import <UIKit/UIKit.h>

@class XMBook;
@class XMReaderConfiguration;
@class XMReadingPosition;

NS_ASSUME_NONNULL_BEGIN

@protocol XMReaderViewControllerDelegate;

@interface XMReaderViewController : UIViewController

@property (nonatomic, strong, readonly) XMBook *book;
@property (nonatomic, strong, readonly) XMReaderConfiguration *configuration;
@property (nonatomic, weak, nullable) id<XMReaderViewControllerDelegate> delegate;
@property (nonatomic, strong, readonly) XMReadingPosition *readingPosition;

- (instancetype)initWithBook:(XMBook *)book
                configuration:(XMReaderConfiguration *)configuration NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil
                         bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
- (void)restoreReadingPosition:(XMReadingPosition *)position animated:(BOOL)animated;

@end

@protocol XMReaderViewControllerDelegate <NSObject>
@optional
- (void)readerViewControllerDidRequestClose:(XMReaderViewController *)readerViewController;
- (void)readerViewController:(XMReaderViewController *)readerViewController
           didUpdatePosition:(XMReadingPosition *)position;
@end

NS_ASSUME_NONNULL_END
