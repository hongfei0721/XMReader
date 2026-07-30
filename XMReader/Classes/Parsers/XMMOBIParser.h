#import <Foundation/Foundation.h>
#import "XMDocumentParser.h"

NS_ASSUME_NONNULL_BEGIN

/// Parses DRM-free PalmDOC/MOBI7 and reflowable KF8/AZW3 documents via libmobi.
@interface XMMOBIParser : NSObject <XMDocumentParser>
@end

NS_ASSUME_NONNULL_END
