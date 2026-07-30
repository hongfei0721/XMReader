#import "XMTextLayout.h"
#import "XMChapter.h"
#import "XMReaderConfiguration.h"
#import "XMReaderUtilities.h"
#import <DTCoreText/DTCoreTextConstants.h>
#import <DTCoreText/DTCoreTextLayouter.h>
#import <DTCoreText/DTCoreTextLayoutFrame.h>
#import <DTCoreText/NSAttributedString+HTML.h>

@interface XMTextLayout ()
@property (nonatomic, strong, readwrite) NSAttributedString *attributedString;
@property (nonatomic, strong, readwrite) DTCoreTextLayouter *layouter;
@property (nonatomic, copy, readwrite) NSArray<DTCoreTextLayoutFrame *> *pageFrames;
@property (nonatomic, copy, readwrite) NSArray<NSValue *> *pageRanges;
@end

@implementation XMTextLayout

+ (instancetype)layoutForChapter:(XMChapter *)chapter
                        pageSize:(CGSize)pageSize
                   configuration:(XMReaderConfiguration *)configuration
                           error:(NSError **)error {
    if (chapter.contentKind != XMChapterContentKindHTML || !chapter.contentURL ||
        pageSize.width < 40.0 || pageSize.height < 40.0) {
        if (error) *error = XMReaderMakeError(XMReaderErrorRendering,
                                               @"The chapter cannot be laid out at this page size.", nil);
        return nil;
    }
    NSDictionary *attributes = [[NSFileManager defaultManager]
        attributesOfItemAtPath:chapter.contentURL.path error:error];
    if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular]) {
        if (error && attributes) {
            *error = XMReaderMakeError(
                XMReaderErrorRendering, @"The chapter content is not a regular file.", nil);
        }
        return nil;
    }
    if ([attributes fileSize] > 32 * 1024 * 1024) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit, @"The chapter is too large to lay out safely.", nil);
        return nil;
    }
    NSData *data = [NSData dataWithContentsOfURL:chapter.contentURL
                                         options:NSDataReadingMappedIfSafe
                                           error:error];
    if (!data) return nil;
    NSMutableDictionary *options = [@{
        NSBaseURLDocumentOption: chapter.contentURL,
        DTMaxImageSize: [NSValue valueWithCGSize:pageSize],
        DTDefaultFontSize: @(configuration.fontSize),
        DTDefaultTextColor: configuration.textColor,
        DTDefaultLineHeightMultiplier: @(configuration.lineHeightMultiple),
        DTUseiOS6Attributes: @YES
    } mutableCopy];
    if (configuration.fontName.length > 0) options[DTDefaultFontName] = configuration.fontName;
    NSAttributedString *attributedString =
        [[NSAttributedString alloc] initWithHTMLData:data options:options documentAttributes:NULL];
    if (!attributedString) {
        if (error) *error = XMReaderMakeError(XMReaderErrorRendering,
                                               @"DTCoreText could not build the chapter text.", nil);
        return nil;
    }
    DTCoreTextLayouter *layouter = [[DTCoreTextLayouter alloc] initWithAttributedString:attributedString];
    NSMutableArray<DTCoreTextLayoutFrame *> *frames = [NSMutableArray array];
    NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
    NSUInteger location = 0;
    CGRect pageRect = (CGRect){CGPointZero, pageSize};
    const NSUInteger maximumPageCount = 20000;
    while (location < attributedString.length && frames.count < maximumPageCount) {
        DTCoreTextLayoutFrame *frame =
            [layouter layoutFrameWithRect:pageRect range:NSMakeRange(location, 0)];
        NSRange visible = frame.visibleStringRange;
        if (visible.location != location || visible.length == 0 ||
            NSMaxRange(visible) > attributedString.length) {
            if (error) {
                *error = XMReaderMakeError(XMReaderErrorRendering,
                                           @"DTCoreText returned a non-progressing page range.", nil);
            }
            return nil;
        }
        [frames addObject:frame];
        [ranges addObject:[NSValue valueWithRange:visible]];
        location = NSMaxRange(visible);
    }
    if (location != attributedString.length || frames.count == 0) {
        if (error) *error = XMReaderMakeError(XMReaderErrorResourceLimit,
                                               @"The chapter produced too many pages.", nil);
        return nil;
    }
    XMTextLayout *layout = [[self alloc] init];
    layout.attributedString = attributedString;
    layout.layouter = layouter;
    layout.pageFrames = frames;
    layout.pageRanges = ranges;
    return layout;
}

@end
