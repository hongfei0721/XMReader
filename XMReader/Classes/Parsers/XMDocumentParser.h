#import <Foundation/Foundation.h>
#import "XMReaderTypes.h"

@class XMBook;

NS_ASSUME_NONNULL_BEGIN

@protocol XMDocumentParser <NSObject>
@property (nonatomic, readonly) XMDocumentFormat format;
- (nullable XMBook *)parseDocumentAtURL:(NSURL *)sourceURL
                             identifier:(NSString *)identifier
                         workDirectoryURL:(NSURL *)workDirectoryURL
                                progress:(NSProgress *)progress
                                   error:(NSError * _Nullable * _Nullable)error;
@end

NS_ASSUME_NONNULL_END
