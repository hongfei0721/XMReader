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

static UIEdgeInsets XMEffectivePageInsets(UIView *view,
                                          XMReaderConfiguration *configuration) {
    UIEdgeInsets insets = configuration.contentInsets;
    UIEdgeInsets safe = view.safeAreaInsets;
    insets.top = MAX(insets.top, safe.top + 56.0);
    insets.bottom = MAX(insets.bottom, safe.bottom + 66.0);
    return insets;
}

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
    CGRect initialFrame = (CGRect){CGPointZero, self.pageLayoutFrame.frame.size};
    self.textView = [[DTAttributedTextContentView alloc] initWithFrame:initialFrame];
    self.textView.backgroundColor = UIColor.clearColor;
    self.textView.layoutFrame = self.pageLayoutFrame;
    self.textView.shouldDrawImages = YES;
    self.textView.shouldDrawLinks = YES;
    [self.view addSubview:self.textView];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets insets = XMEffectivePageInsets(self.view, self.configuration);
    self.textView.frame = UIEdgeInsetsInsetRect(self.view.bounds, insets);
    // DTCoreText invalidates the current bounds when a pre-built layout frame is
    // assigned. Safe-area layout resolves those bounds after viewDidLoad, so
    // request one draw pass with the final non-zero size.
    [self.textView setNeedsDisplay];
}

@end
