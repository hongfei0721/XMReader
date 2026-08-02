#import "XMReaderViewController.h"
#import "XMBook.h"
#import "XMChapter.h"
#import "XMReaderConfiguration.h"
#import "XMReadingPosition.h"
#import "XMReadingProgressStore.h"
#import "XMTextLayout.h"
#import "XMTextPageViewController.h"
#import "XMTOCViewController.h"
#import <PDFKit/PDFKit.h>

@interface XMReaderViewController () <
    UIPageViewControllerDataSource,
    UIPageViewControllerDelegate,
    UIGestureRecognizerDelegate
>
@property (nonatomic, strong, readwrite) XMBook *book;
@property (nonatomic, strong, readwrite) XMReaderConfiguration *configuration;
@property (nonatomic, strong) UIPageViewController *pageViewController;
@property (nonatomic, strong) NSCache<NSNumber *, XMTextLayout *> *layoutCache;
@property (nonatomic, strong) NSMutableArray<UIButton *> *chromeButtons;
@property (nonatomic, assign) CGSize paginationSize;
@property (nonatomic, assign) NSUInteger currentChapterIndex;
@property (nonatomic, assign) NSUInteger currentTextPageIndex;
@property (nonatomic, assign) NSUInteger currentPDFPageIndex;
@property (nonatomic, strong) PDFView *PDFView;
@property (nonatomic, strong) PDFDocument *PDFDocument;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIView *bottomBar;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *progressLabel;
@property (nonatomic, strong) UISlider *progressSlider;
@property (nonatomic, assign) BOOL chromeHidden;
@property (nonatomic, strong) XMReadingPosition *pendingPosition;
@property (nonatomic, assign) BOOL consumedInitialPosition;
@property (nonatomic, assign) BOOL displayedInitialTextPage;
@end

static UIEdgeInsets XMEffectiveReaderInsets(UIView *view,
                                            XMReaderConfiguration *configuration) {
    UIEdgeInsets insets = configuration.contentInsets;
    UIEdgeInsets safe = view.safeAreaInsets;
    insets.top = MAX(insets.top, safe.top + 56.0);
    insets.bottom = MAX(insets.bottom, safe.bottom + 66.0);
    return insets;
}

@implementation XMReaderViewController

- (instancetype)initWithBook:(XMBook *)book configuration:(XMReaderConfiguration *)configuration {
    NSParameterAssert(book);
    NSParameterAssert(configuration);
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _book = book;
        _configuration = [configuration copy];
        _layoutCache = [[NSCache alloc] init];
        _layoutCache.countLimit = 3;
        _layoutCache.totalCostLimit = 20000;
        _chromeButtons = [NSMutableArray array];
        _currentChapterIndex = 0;
        _currentTextPageIndex = 0;
        _currentPDFPageIndex = 0;
        self.modalPresentationStyle = UIModalPresentationFullScreen;
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = self.configuration.backgroundColor;
    if (self.book.format == XMDocumentFormatPDF) {
        [self setupPDFReader];
    } else {
        [self setupTextReader];
    }
    [self setupChrome];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                          action:@selector(toggleChrome)];
    tap.cancelsTouchesInView = NO;
    tap.delegate = self;
    [self.view addGestureRecognizer:tap];
    [self consumeInitialPositionIfNeeded];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self consumeInitialPositionIfNeeded];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.book.format == XMDocumentFormatPDF) return;
    UIEdgeInsets insets = XMEffectiveReaderInsets(self.view, self.configuration);
    CGSize size = CGSizeMake(MAX(0, self.view.bounds.size.width - insets.left - insets.right),
                             MAX(0, self.view.bounds.size.height - insets.top - insets.bottom));
    if (size.width < 40.0 || size.height < 40.0) return;
    if (fabs(size.width - self.paginationSize.width) > 0.5 ||
        fabs(size.height - self.paginationSize.height) > 0.5) {
        XMReadingPosition *position = self.displayedInitialTextPage ? self.readingPosition : self.pendingPosition;
        self.paginationSize = size;
        [self.layoutCache removeAllObjects];
        self.displayedInitialTextPage = NO;
        [self displayTextPosition:position ?: [[XMReadingPosition alloc]
            initWithBookIdentifier:self.book.identifier
                      chapterIndex:0
                 characterLocation:0
                      PDFPageIndex:0] animated:NO];
    }
}

#pragma mark - Setup

- (void)setupTextReader {
    self.pageViewController = [[UIPageViewController alloc]
        initWithTransitionStyle:UIPageViewControllerTransitionStyleScroll
        navigationOrientation:UIPageViewControllerNavigationOrientationHorizontal
        options:@{UIPageViewControllerOptionInterPageSpacingKey: @12.0}];
    self.pageViewController.dataSource = self;
    self.pageViewController.delegate = self;
    [self addChildViewController:self.pageViewController];
    self.pageViewController.view.frame = self.view.bounds;
    self.pageViewController.view.autoresizingMask =
        UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.pageViewController.view];
    [self.pageViewController didMoveToParentViewController:self];
}

- (void)setupPDFReader {
    self.PDFDocument = [[PDFDocument alloc] initWithURL:self.book.sourceURL];
    self.PDFView = [[PDFView alloc] initWithFrame:self.view.bounds];
    self.PDFView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.PDFView.document = self.PDFDocument;
    self.PDFView.autoScales = YES;
    self.PDFView.displayMode = kPDFDisplaySinglePage;
    self.PDFView.displayDirection = kPDFDisplayDirectionHorizontal;
    self.PDFView.displaysPageBreaks = YES;
    self.PDFView.pageBreakMargins = UIEdgeInsetsMake(8, 8, 8, 8);
    self.PDFView.backgroundColor = self.configuration.backgroundColor;
    [self.PDFView usePageViewController:YES
                        withViewOptions:@{UIPageViewControllerOptionInterPageSpacingKey: @12.0}];
    [self.view addSubview:self.PDFView];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(PDFPageChanged:)
                                                 name:PDFViewPageChangedNotification
                                               object:self.PDFView];
}

- (UIButton *)buttonWithTitle:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:self.configuration.textColor forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self.chromeButtons addObject:button];
    return button;
}

- (void)setupChrome {
    UIColor *barColor = [self.configuration.backgroundColor colorWithAlphaComponent:0.96];
    self.topBar = [[UIView alloc] init];
    self.topBar.backgroundColor = barColor;
    self.topBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.topBar];

    UIButton *close = [self buttonWithTitle:@"关闭" action:@selector(closeReader)];
    UIButton *toc = [self buttonWithTitle:@"目录" action:@selector(showTableOfContents)];
    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    self.titleLabel.textColor = self.configuration.textColor;
    self.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.titleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    UIStackView *topStack = [[UIStackView alloc] initWithArrangedSubviews:@[close, self.titleLabel, toc]];
    topStack.axis = UILayoutConstraintAxisHorizontal;
    topStack.alignment = UIStackViewAlignmentCenter;
    topStack.distribution = UIStackViewDistributionFill;
    topStack.spacing = 12;
    topStack.translatesAutoresizingMaskIntoConstraints = NO;
    [close.widthAnchor constraintEqualToConstant:48].active = YES;
    [toc.widthAnchor constraintEqualToConstant:48].active = YES;
    [self.topBar addSubview:topStack];

    self.bottomBar = [[UIView alloc] init];
    self.bottomBar.backgroundColor = barColor;
    self.bottomBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.bottomBar];
    UIButton *smaller = [self buttonWithTitle:@"A−" action:@selector(decreaseFont)];
    UIButton *larger = [self buttonWithTitle:@"A+" action:@selector(increaseFont)];
    UIButton *theme = [self buttonWithTitle:@"主题" action:@selector(cycleTheme)];
    self.progressSlider = [[UISlider alloc] init];
    self.progressSlider.minimumValue = 0;
    self.progressSlider.maximumValue = 1;
    [self.progressSlider addTarget:self action:@selector(seekFromSlider:)
                   forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    self.progressLabel = [[UILabel alloc] init];
    self.progressLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.progressLabel.textColor = self.configuration.secondaryTextColor;
    self.progressLabel.textAlignment = NSTextAlignmentRight;
    UIStackView *bottomStack =
        [[UIStackView alloc] initWithArrangedSubviews:@[smaller, larger, theme,
                                                        self.progressSlider, self.progressLabel]];
    bottomStack.axis = UILayoutConstraintAxisHorizontal;
    bottomStack.alignment = UIStackViewAlignmentCenter;
    bottomStack.spacing = 10;
    bottomStack.translatesAutoresizingMaskIntoConstraints = NO;
    [smaller.widthAnchor constraintEqualToConstant:38].active = YES;
    [larger.widthAnchor constraintEqualToConstant:38].active = YES;
    [theme.widthAnchor constraintEqualToConstant:42].active = YES;
    [self.progressLabel.widthAnchor constraintEqualToConstant:58].active = YES;
    [self.bottomBar addSubview:bottomStack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.topBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.topBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.topBar.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.topBar.bottomAnchor constraintEqualToAnchor:safe.topAnchor constant:48],
        [topStack.leadingAnchor constraintEqualToAnchor:self.topBar.leadingAnchor constant:12],
        [topStack.trailingAnchor constraintEqualToAnchor:self.topBar.trailingAnchor constant:-12],
        [topStack.bottomAnchor constraintEqualToAnchor:self.topBar.bottomAnchor constant:-6],
        [topStack.heightAnchor constraintEqualToConstant:40],
        [self.bottomBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.bottomBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.bottomBar.topAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-58],
        [self.bottomBar.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [bottomStack.leadingAnchor constraintEqualToAnchor:self.bottomBar.leadingAnchor constant:14],
        [bottomStack.trailingAnchor constraintEqualToAnchor:self.bottomBar.trailingAnchor constant:-14],
        [bottomStack.topAnchor constraintEqualToAnchor:self.bottomBar.topAnchor constant:7],
        [bottomStack.heightAnchor constraintEqualToConstant:44],
    ]];
    [self updateChromeAppearance];
    [self updateChrome];
}

#pragma mark - Text pagination

- (XMTextLayout *)layoutForChapterIndex:(NSUInteger)chapterIndex {
    if (chapterIndex >= self.book.chapters.count) return nil;
    NSNumber *key = @(chapterIndex);
    XMTextLayout *layout = [self.layoutCache objectForKey:key];
    if (layout) return layout;
    NSError *error = nil;
    layout = [XMTextLayout layoutForChapter:self.book.chapters[chapterIndex]
                                   pageSize:self.paginationSize
                              configuration:self.configuration
                                      error:&error];
    if (layout) {
        [self.layoutCache setObject:layout
                             forKey:key
                               cost:MIN(layout.pageFrames.count, (NSUInteger)NSIntegerMax)];
    }
    return layout;
}

- (XMTextPageViewController *)textPageControllerForChapter:(NSUInteger)chapterIndex
                                                      page:(NSUInteger)pageIndex {
    XMTextLayout *layout = [self layoutForChapterIndex:chapterIndex];
    if (!layout || pageIndex >= layout.pageFrames.count) return nil;
    return [[XMTextPageViewController alloc]
        initWithLayoutFrame:layout.pageFrames[pageIndex]
             chapterIndex:chapterIndex
                pageIndex:pageIndex
           characterRange:layout.pageRanges[pageIndex].rangeValue
            configuration:self.configuration];
}

- (NSUInteger)pageIndexForCharacterLocation:(NSUInteger)location layout:(XMTextLayout *)layout {
    NSUInteger low = 0;
    NSUInteger high = layout.pageRanges.count;
    while (low < high) {
        NSUInteger middle = low + (high - low) / 2;
        NSRange range = layout.pageRanges[middle].rangeValue;
        if (location < range.location) {
            high = middle;
        } else if (location >= NSMaxRange(range)) {
            low = middle + 1;
        } else {
            return middle;
        }
    }
    return layout.pageRanges.count > 0 ? MIN(low, layout.pageRanges.count - 1) : 0;
}

- (void)displayTextPosition:(XMReadingPosition *)position animated:(BOOL)animated {
    if (self.paginationSize.width < 40 || self.paginationSize.height < 40 ||
        self.book.chapters.count == 0) {
        self.pendingPosition = position;
        return;
    }
    NSUInteger chapterIndex = MIN(position.chapterIndex, self.book.chapters.count - 1);
    XMTextLayout *layout = [self layoutForChapterIndex:chapterIndex];
    if (!layout) return;
    NSUInteger pageIndex = [self pageIndexForCharacterLocation:position.characterLocation layout:layout];
    XMTextPageViewController *page =
        [self textPageControllerForChapter:chapterIndex page:pageIndex];
    if (!page) return;
    UIPageViewControllerNavigationDirection direction =
        chapterIndex > self.currentChapterIndex ||
        (chapterIndex == self.currentChapterIndex && pageIndex >= self.currentTextPageIndex)
            ? UIPageViewControllerNavigationDirectionForward
            : UIPageViewControllerNavigationDirectionReverse;
    self.currentChapterIndex = chapterIndex;
    self.currentTextPageIndex = pageIndex;
    self.displayedInitialTextPage = YES;
    [self.pageViewController setViewControllers:@[page]
                                      direction:direction
                                       animated:animated
                                     completion:nil];
    [self didUpdateReadingPosition];
}

- (UIViewController *)pageViewController:(UIPageViewController *)pageViewController
      viewControllerBeforeViewController:(UIViewController *)viewController {
    XMTextPageViewController *page = (XMTextPageViewController *)viewController;
    if (page.pageIndex > 0) {
        return [self textPageControllerForChapter:page.chapterIndex page:page.pageIndex - 1];
    }
    if (page.chapterIndex == 0) return nil;
    NSUInteger previousChapter = page.chapterIndex - 1;
    XMTextLayout *layout = [self layoutForChapterIndex:previousChapter];
    return layout.pageFrames.count > 0
        ? [self textPageControllerForChapter:previousChapter page:layout.pageFrames.count - 1] : nil;
}

- (UIViewController *)pageViewController:(UIPageViewController *)pageViewController
       viewControllerAfterViewController:(UIViewController *)viewController {
    XMTextPageViewController *page = (XMTextPageViewController *)viewController;
    XMTextLayout *layout = [self layoutForChapterIndex:page.chapterIndex];
    if (page.pageIndex + 1 < layout.pageFrames.count) {
        return [self textPageControllerForChapter:page.chapterIndex page:page.pageIndex + 1];
    }
    if (page.chapterIndex + 1 >= self.book.chapters.count) return nil;
    return [self textPageControllerForChapter:page.chapterIndex + 1 page:0];
}

- (void)pageViewController:(UIPageViewController *)pageViewController
        didFinishAnimating:(BOOL)finished
   previousViewControllers:(NSArray<UIViewController *> *)previousViewControllers
       transitionCompleted:(BOOL)completed {
    if (!completed) return;
    XMTextPageViewController *page = (XMTextPageViewController *)pageViewController.viewControllers.firstObject;
    self.currentChapterIndex = page.chapterIndex;
    self.currentTextPageIndex = page.pageIndex;
    [self didUpdateReadingPosition];
}

#pragma mark - Position

- (XMReadingPosition *)readingPosition {
    if (self.book.format == XMDocumentFormatPDF) {
        return [[XMReadingPosition alloc] initWithBookIdentifier:self.book.identifier
                                                   chapterIndex:self.currentChapterIndex
                                              characterLocation:0
                                                   PDFPageIndex:self.currentPDFPageIndex];
    }
    XMTextPageViewController *page =
        (XMTextPageViewController *)self.pageViewController.viewControllers.firstObject;
    NSUInteger chapterIndex = [page isKindOfClass:XMTextPageViewController.class]
        ? page.chapterIndex : self.currentChapterIndex;
    NSUInteger location = [page isKindOfClass:XMTextPageViewController.class]
        ? page.characterRange.location : 0;
    return [[XMReadingPosition alloc] initWithBookIdentifier:self.book.identifier
                                               chapterIndex:chapterIndex
                                          characterLocation:location
                                               PDFPageIndex:0];
}

- (void)restoreReadingPosition:(XMReadingPosition *)position animated:(BOOL)animated {
    if (![position.bookIdentifier isEqualToString:self.book.identifier]) return;
    self.pendingPosition = position;
    if (!self.isViewLoaded) return;
    if (self.book.format == XMDocumentFormatPDF) {
        if (self.PDFDocument.pageCount == 0) return;
        PDFPage *page = [self.PDFDocument pageAtIndex:MIN(position.PDFPageIndex,
                                                          self.PDFDocument.pageCount - 1)];
        if (page) [self.PDFView goToPage:page];
    } else {
        [self displayTextPosition:position animated:animated];
    }
}

- (void)consumeInitialPositionIfNeeded {
    if (self.consumedInitialPosition) return;
    self.consumedInitialPosition = YES;
    XMReadingPosition *position = self.pendingPosition;
    if (!position && self.configuration.remembersPosition) {
        position = [XMReadingProgressStore positionForBookIdentifier:self.book.identifier];
    }
    if (position) {
        [self restoreReadingPosition:position animated:NO];
    } else if (self.book.format == XMDocumentFormatPDF) {
        [self PDFPageChanged:nil];
    }
}

- (void)didUpdateReadingPosition {
    XMReadingPosition *position = self.readingPosition;
    if (self.configuration.remembersPosition) [XMReadingProgressStore savePosition:position];
    if ([self.delegate respondsToSelector:@selector(readerViewController:didUpdatePosition:)]) {
        [self.delegate readerViewController:self didUpdatePosition:position];
    }
    [self updateChrome];
}

#pragma mark - PDF

- (NSUInteger)chapterIndexForPDFPage:(NSUInteger)pageIndex {
    __block NSUInteger bestIndex = 0;
    __block NSUInteger bestPage = 0;
    [self.book.chapters enumerateObjectsUsingBlock:^(XMChapter *chapter, NSUInteger index, BOOL *stop) {
        if (chapter.PDFPageIndex <= pageIndex && chapter.PDFPageIndex >= bestPage) {
            bestIndex = index;
            bestPage = chapter.PDFPageIndex;
        }
    }];
    return bestIndex;
}

- (void)PDFPageChanged:(NSNotification *)notification {
    PDFPage *page = self.PDFView.currentPage;
    if (!page) return;
    NSInteger index = [self.PDFDocument indexForPage:page];
    if (index == NSNotFound) return;
    self.currentPDFPageIndex = (NSUInteger)index;
    self.currentChapterIndex = [self chapterIndexForPDFPage:self.currentPDFPageIndex];
    [self didUpdateReadingPosition];
}

#pragma mark - Chrome and actions

- (void)updateChrome {
    if (self.book.chapters.count > 0 && self.currentChapterIndex < self.book.chapters.count) {
        self.titleLabel.text = self.book.chapters[self.currentChapterIndex].title;
    } else {
        self.titleLabel.text = self.book.title;
    }
    if (self.book.format == XMDocumentFormatPDF) {
        NSUInteger count = MAX(self.book.pageCount, 1);
        self.progressSlider.value = (float)(self.currentPDFPageIndex + 1) / (float)count;
        self.progressLabel.text = [NSString stringWithFormat:@"%lu/%lu",
                                   (unsigned long)self.currentPDFPageIndex + 1,
                                   (unsigned long)count];
    } else {
        XMTextLayout *layout = [self.layoutCache objectForKey:@(self.currentChapterIndex)];
        if (!layout && self.paginationSize.width >= 40 && self.paginationSize.height >= 40) {
            layout = [self layoutForChapterIndex:self.currentChapterIndex];
        }
        NSUInteger pages = MAX(layout.pageFrames.count, 1);
        double chapterFraction = (double)self.currentTextPageIndex / (double)pages;
        self.progressSlider.value =
            (float)((self.currentChapterIndex + chapterFraction) / MAX(self.book.chapters.count, 1));
        self.progressLabel.text = [NSString stringWithFormat:@"%lu/%lu",
                                   (unsigned long)self.currentTextPageIndex + 1,
                                   (unsigned long)pages];
    }
}

- (void)toggleChrome {
    self.chromeHidden = !self.chromeHidden;
    [UIView animateWithDuration:0.2 animations:^{
        self.topBar.alpha = self.chromeHidden ? 0 : 1;
        self.bottomBar.alpha = self.chromeHidden ? 0 : 1;
    }];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    return ![touch.view isKindOfClass:UIControl.class];
}

- (void)closeReader {
    if ([self.delegate respondsToSelector:@selector(readerViewControllerDidRequestClose:)]) {
        [self.delegate readerViewControllerDidRequestClose:self];
    } else if (self.presentingViewController) {
        [self dismissViewControllerAnimated:YES completion:nil];
    } else {
        [self.navigationController popViewControllerAnimated:YES];
    }
}

- (void)showTableOfContents {
    if (self.book.chapters.count == 0) return;
    __weak __typeof__(self) weakSelf = self;
    XMTOCViewController *contents = [[XMTOCViewController alloc]
        initWithChapters:self.book.chapters
           selectedIndex:self.currentChapterIndex
           configuration:self.configuration
               selection:^(NSUInteger index) {
                   __strong __typeof__(weakSelf) self = weakSelf;
                   [self dismissViewControllerAnimated:YES completion:^{
                       if (self.book.format == XMDocumentFormatPDF) {
                           PDFPage *page = [self.PDFDocument pageAtIndex:self.book.chapters[index].PDFPageIndex];
                           if (page) [self.PDFView goToPage:page];
                       } else {
                           [self displayTextPosition:[[XMReadingPosition alloc]
                               initWithBookIdentifier:self.book.identifier
                                       chapterIndex:index
                                  characterLocation:0
                                       PDFPageIndex:0] animated:NO];
                       }
                   }];
               }];
    UINavigationController *navigation =
        [[UINavigationController alloc] initWithRootViewController:contents];
    contents.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                     target:self
                                                     action:@selector(dismissTableOfContents)];
    [self presentViewController:navigation animated:YES completion:nil];
}

- (void)dismissTableOfContents {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)seekFromSlider:(UISlider *)slider {
    if (self.book.format == XMDocumentFormatPDF) {
        if (self.book.pageCount == 0 || self.PDFDocument.pageCount == 0) return;
        NSUInteger pageIndex = MIN((NSUInteger)floor(slider.value * self.book.pageCount),
                                   self.book.pageCount - 1);
        PDFPage *page = [self.PDFDocument pageAtIndex:pageIndex];
        if (page) [self.PDFView goToPage:page];
    } else {
        if (self.book.chapters.count == 0) return;
        NSUInteger chapterIndex = MIN((NSUInteger)floor(slider.value * self.book.chapters.count),
                                      self.book.chapters.count - 1);
        [self displayTextPosition:[[XMReadingPosition alloc]
            initWithBookIdentifier:self.book.identifier
                    chapterIndex:chapterIndex
               characterLocation:0
                    PDFPageIndex:0] animated:NO];
    }
}

- (void)repaginatePreservingPosition {
    XMReadingPosition *position = self.readingPosition;
    [self.layoutCache removeAllObjects];
    [self updateChromeAppearance];
    if (self.book.format == XMDocumentFormatPDF) {
        self.PDFView.backgroundColor = self.configuration.backgroundColor;
        [self updateChrome];
    } else {
        [self displayTextPosition:position animated:NO];
    }
}

- (void)updateChromeAppearance {
    UIColor *backgroundColor = self.configuration.backgroundColor;
    UIColor *textColor = self.configuration.textColor;
    UIColor *secondaryTextColor = self.configuration.secondaryTextColor;
    self.view.backgroundColor = backgroundColor;
    self.topBar.backgroundColor = [backgroundColor colorWithAlphaComponent:0.96];
    self.bottomBar.backgroundColor = [backgroundColor colorWithAlphaComponent:0.96];
    self.titleLabel.textColor = textColor;
    self.progressLabel.textColor = secondaryTextColor;
    self.progressSlider.minimumTrackTintColor = textColor;
    self.progressSlider.maximumTrackTintColor = secondaryTextColor;
    for (UIButton *button in self.chromeButtons) {
        [button setTitleColor:textColor forState:UIControlStateNormal];
    }
}

- (void)decreaseFont {
    self.configuration.fontSize = MAX(12.0, self.configuration.fontSize - 1.0);
    [self repaginatePreservingPosition];
}

- (void)increaseFont {
    self.configuration.fontSize = MIN(36.0, self.configuration.fontSize + 1.0);
    [self repaginatePreservingPosition];
}

- (void)cycleTheme {
    self.configuration.theme = (self.configuration.theme + 1) % 3;
    [self repaginatePreservingPosition];
}

@end
