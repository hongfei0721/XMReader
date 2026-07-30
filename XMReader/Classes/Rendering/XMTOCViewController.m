#import "XMTOCViewController.h"
#import "XMChapter.h"
#import "XMReaderConfiguration.h"

@interface XMTOCViewController ()
@property (nonatomic, copy) NSArray<XMChapter *> *chapters;
@property (nonatomic, assign) NSUInteger selectedIndex;
@property (nonatomic, strong) XMReaderConfiguration *configuration;
@property (nonatomic, copy) void (^selection)(NSUInteger index);
@end

@implementation XMTOCViewController

- (instancetype)initWithChapters:(NSArray<XMChapter *> *)chapters
                    selectedIndex:(NSUInteger)selectedIndex
                    configuration:(XMReaderConfiguration *)configuration
                        selection:(void (^)(NSUInteger))selection {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _chapters = [chapters copy];
        _selectedIndex = selectedIndex;
        _configuration = configuration;
        _selection = [selection copy];
        self.title = @"目录";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = self.configuration.backgroundColor;
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:@"chapter"];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.chapters.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"chapter" forIndexPath:indexPath];
    XMChapter *chapter = self.chapters[indexPath.row];
    UIListContentConfiguration *content = [UIListContentConfiguration cellConfiguration];
    content.text = chapter.title;
    content.textProperties.color = self.configuration.textColor;
    content.directionalLayoutMargins =
        NSDirectionalEdgeInsetsMake(0, 16.0 + chapter.nestingLevel * 18.0, 0, 12.0);
    cell.contentConfiguration = content;
    cell.backgroundColor = UIColor.clearColor;
    cell.accessoryType = indexPath.row == self.selectedIndex
        ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.selection) self.selection(indexPath.row);
}

@end
