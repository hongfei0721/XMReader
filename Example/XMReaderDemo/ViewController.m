#import "ViewController.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <XMReader/XMReader.h>

@interface ViewController () <UIDocumentPickerDelegate>
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIActivityIndicatorView *activityIndicator;
@property (nonatomic, strong) NSProgress *importProgress;
@property (nonatomic, assign) BOOL recordingDemoStarted;
@end

@implementation ViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"XMReader Demo";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    UILabel *headline = [[UILabel alloc] init];
    headline.text = @"EPUB · TXT · DOCX · PDF\nMOBI · AZW3";
    headline.font = [UIFont systemFontOfSize:28 weight:UIFontWeightBold];
    headline.textAlignment = NSTextAlignmentCenter;
    headline.numberOfLines = 0;

    UILabel *description = [[UILabel alloc] init];
    description.text = @"选择本地电子书，XMReader 会解析、缓存并打开阅读界面。";
    description.font = [UIFont systemFontOfSize:16];
    description.textColor = UIColor.secondaryLabelColor;
    description.textAlignment = NSTextAlignmentCenter;
    description.numberOfLines = 0;

    UIButton *openButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [openButton setTitle:@"选择电子书" forState:UIControlStateNormal];
    openButton.titleLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    openButton.backgroundColor = UIColor.systemBlueColor;
    [openButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    openButton.layer.cornerRadius = 12;
    [openButton.heightAnchor constraintEqualToConstant:52].active = YES;
    [openButton addTarget:self action:@selector(chooseDocument)
         forControlEvents:UIControlEventTouchUpInside];

    self.activityIndicator = [[UIActivityIndicatorView alloc]
        initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.text = @"支持 iOS 14+，解析在后台串行队列执行";
    self.statusLabel.font = [UIFont systemFontOfSize:13];
    self.statusLabel.textColor = UIColor.tertiaryLabelColor;
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.numberOfLines = 0;

    UIStackView *stack = [[UIStackView alloc]
        initWithArrangedSubviews:@[headline, description, openButton,
                                   self.activityIndicator, self.statusLabel]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 22;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:28],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-28],
        [stack.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
    ]];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.recordingDemoStarted ||
        ![NSProcessInfo.processInfo.arguments containsObject:@"--record-demo"]) {
        return;
    }
    self.recordingDemoStarted = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [self startRecordingDemo];
    });
}

- (void)chooseDocument {
    NSMutableArray<UTType *> *types = [NSMutableArray array];
    for (NSString *extension in @[@"epub", @"txt", @"docx", @"pdf", @"mobi", @"azw3"]) {
        UTType *type = [UTType typeWithFilenameExtension:extension];
        if (type) [types addObject:type];
    }
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller
    didPickDocumentsAtURLs:(NSArray<NSURL *> *)URLs {
    NSURL *URL = URLs.firstObject;
    if (!URL) return;
    [self openDocumentAtURL:URL recordingMode:NO];
}

- (void)openDocumentAtURL:(NSURL *)URL recordingMode:(BOOL)recordingMode {
    [self.activityIndicator startAnimating];
    self.statusLabel.text = [NSString stringWithFormat:@"正在解析 %@", URL.lastPathComponent];
    __weak typeof(self) weakSelf = self;
    self.importProgress = [[XMReaderService sharedService]
        openDocumentAtURL:URL completion:^(XMBook *book, NSError *error) {
            __strong typeof(weakSelf) self = weakSelf;
            [self.activityIndicator stopAnimating];
            if (!book) {
                self.statusLabel.text = error.localizedDescription;
                return;
            }
            self.statusLabel.text = [NSString stringWithFormat:@"%@ · %lu 个目录项",
                                     book.title, (unsigned long)book.chapters.count];
            XMReaderViewController *reader = [[XMReaderViewController alloc]
                initWithBook:book configuration:XMReaderConfiguration.defaultConfiguration];
            [self presentViewController:reader animated:YES completion:^{
                if (recordingMode) [self scheduleRecordingTourForReader:reader];
            }];
        }];
}

#pragma mark - Automated recording tour

- (void)startRecordingDemo {
    NSArray<NSString *> *chapters = @[
        @"第一章 打开一本书",
        @"第二章 流畅分页",
        @"第三章 阅读主题",
        @"第四章 目录与进度",
        @"第五章 多格式支持",
    ];
    NSArray<NSString *> *paragraphs = @[
        @"XMReader 使用 Objective-C 构建，把本地文档转换成适合连续阅读的章节内容。",
        @"阅读位置记录章节与字符偏移，字号或屏幕尺寸变化后仍能回到刚才的位置。",
        @"页面使用清晰的中文排版，留白、行距和颜色都围绕长时间阅读进行设计。",
        @"轻点目录可以快速切换章节，底部进度条则适合在整本书之间快速跳转。",
        @"纸张、护眼与夜间主题可以随时切换，文本会自动重新分页。",
        @"同一个接口支持 EPUB、TXT、DOCX、PDF，以及可选的无 DRM MOBI 与 AZW3。",
        @"解析、缓存、分页和阅读会话保持清晰分层，方便在真实 App 中继续扩展。",
        @"这段内容由 Demo 在录屏模式下生成，不会改变普通文件选择和阅读流程。",
    ];
    NSMutableString *text = [NSMutableString stringWithString:
        @"XMReader 演示读本\n一段真实运行的多格式阅读器体验。\n\n"];
    for (NSUInteger chapterIndex = 0; chapterIndex < chapters.count; chapterIndex++) {
        [text appendFormat:@"%@\n", chapters[chapterIndex]];
        for (NSUInteger repeat = 0; repeat < 2; repeat++) {
            for (NSString *paragraph in paragraphs) {
                [text appendFormat:@"%@\n\n", paragraph];
            }
        }
    }

    NSURL *URL = [[NSURL fileURLWithPath:NSTemporaryDirectory()]
        URLByAppendingPathComponent:@"XMReader-Demo-Book.txt"];
    NSError *error = nil;
    if (![text writeToURL:URL atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
        self.statusLabel.text = error.localizedDescription;
        return;
    }
    [self openDocumentAtURL:URL recordingMode:YES];
}

- (UIButton *)buttonWithTitle:(NSString *)title inView:(UIView *)view {
    if ([view isKindOfClass:UIButton.class] &&
        [((UIButton *)view).currentTitle isEqualToString:title]) {
        return (UIButton *)view;
    }
    for (UIView *subview in view.subviews) {
        UIButton *button = [self buttonWithTitle:title inView:subview];
        if (button) return button;
    }
    return nil;
}

- (UISlider *)sliderInView:(UIView *)view {
    if ([view isKindOfClass:UISlider.class]) return (UISlider *)view;
    for (UIView *subview in view.subviews) {
        UISlider *slider = [self sliderInView:subview];
        if (slider) return slider;
    }
    return nil;
}

- (void)scheduleRecordingTourForReader:(XMReaderViewController *)reader {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIButton *larger = [self buttonWithTitle:@"A+" inView:reader.view];
        [larger sendActionsForControlEvents:UIControlEventTouchUpInside];
        [larger sendActionsForControlEvents:UIControlEventTouchUpInside];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [[self buttonWithTitle:@"主题" inView:reader.view]
            sendActionsForControlEvents:UIControlEventTouchUpInside];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(9.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UISlider *slider = [self sliderInView:reader.view];
        slider.value = 0.46;
        [slider sendActionsForControlEvents:UIControlEventTouchUpInside];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(12.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [[self buttonWithTitle:@"目录" inView:reader.view]
            sendActionsForControlEvents:UIControlEventTouchUpInside];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(16.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UINavigationController *navigation =
            [reader.presentedViewController isKindOfClass:UINavigationController.class]
                ? (UINavigationController *)reader.presentedViewController : nil;
        UITableViewController *contents =
            [navigation.topViewController isKindOfClass:UITableViewController.class]
                ? (UITableViewController *)navigation.topViewController : nil;
        NSIndexPath *indexPath = [NSIndexPath indexPathForRow:2 inSection:0];
        if (contents && [contents.tableView numberOfRowsInSection:0] > indexPath.row) {
            [contents.tableView selectRowAtIndexPath:indexPath
                                            animated:YES
                                      scrollPosition:UITableViewScrollPositionMiddle];
            id<UITableViewDelegate> delegate = contents.tableView.delegate;
            if ([delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) {
                [delegate tableView:contents.tableView didSelectRowAtIndexPath:indexPath];
            }
        }
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [[self buttonWithTitle:@"主题" inView:reader.view]
            sendActionsForControlEvents:UIControlEventTouchUpInside];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(23.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UISlider *slider = [self sliderInView:reader.view];
        slider.value = 0.82;
        [slider sendActionsForControlEvents:UIControlEventTouchUpInside];
    });
}

@end
