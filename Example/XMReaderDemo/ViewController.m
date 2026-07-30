#import "ViewController.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <XMReader/XMReader.h>

@interface ViewController () <UIDocumentPickerDelegate>
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIActivityIndicatorView *activityIndicator;
@property (nonatomic, strong) NSProgress *importProgress;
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
            [self presentViewController:reader animated:YES completion:nil];
        }];
}

@end
