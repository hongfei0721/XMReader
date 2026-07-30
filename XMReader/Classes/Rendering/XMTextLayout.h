#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class XMChapter;
@class XMReaderConfiguration;
@class DTCoreTextLayouter;
@class DTCoreTextLayoutFrame;

NS_ASSUME_NONNULL_BEGIN

@interface XMTextLayout : NSObject
@property (nonatomic, strong, readonly) NSAttributedString *attributedString;
@property (nonatomic, strong, readonly) DTCoreTextLayouter *layouter;
@property (nonatomic, copy, readonly) NSArray<DTCoreTextLayoutFrame *> *pageFrames;
@property (nonatomic, copy, readonly) NSArray<NSValue *> *pageRanges;

+ (nullable instancetype)layoutForChapter:(XMChapter *)chapter
                              pageSize:(CGSize)pageSize
                         configuration:(XMReaderConfiguration *)configuration
                                 error:(NSError * _Nullable * _Nullable)error;
@end

NS_ASSUME_NONNULL_END
