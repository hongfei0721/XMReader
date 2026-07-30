#import "XMTextPageViewController.h"
#import "XMReaderConfiguration.h"
#import <DTCoreText/DTAttributedTextContentView.h>
#import <DTCoreText/DTCoreTextLayoutFrame.h>

@interface XMTextPageViewController ()
@property (nonatomic, strong) DTCoreTextLayoutFrame *pageLayoutFrame;
@property (nonatomic, strong) XMReaderConfiguration *configuration;
@property (nonatomic, assign, readwrite) NSUInteger chapterIndex;
@property (nonatomic, assign, readwrite) NSUInteger pageIndex;
@property (nonatomic, assign, readwrite) NSRange characterRange;
@property (nonatomic, strong) DTAttributedTextContentView *textView;
@end

@implementation XMTextPageViewController

- (instancetype)initWithLayoutFrame:(DTCoreTextLayoutFrame *)layoutFrame
                     chapterIndex:(NSUInteger)chapterIndex
                        pageIndex:(NSUInteger)pageIndex
                   characterRange:(NSRange)characterRange
                    configuration:(XMReaderConfiguration *)configuration {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _pageLayoutFrame = layoutFrame;
        _chapterIndex = chapterIndex;
        _pageIndex = pageIndex;
        _characterRange = characterRange;
        _configuration = configuration;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = self.configuration.backgroundColor;
    self.textView = [[DTAttributedTextContentView alloc] initWithFrame:CGRectZero];
    self.textView.backgroundColor = UIColor.clearColor;
    self.textView.layoutFrame = self.pageLayoutFrame;
    self.textView.shouldDrawImages = YES;
    self.textView.shouldDrawLinks = YES;
    self.textView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.textView];
    UIEdgeInsets insets = self.configuration.contentInsets;
    [NSLayoutConstraint activateConstraints:@[
        [self.textView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:insets.left],
        [self.textView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-insets.right],
        [self.textView.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:insets.top],
        [self.textView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-insets.bottom],
    ]];
}

@end
