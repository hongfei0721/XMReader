#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "XMReaderTypes.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSError *XMReaderMakeError(XMReaderErrorCode code,
                                              NSString *description,
                                              NSError * _Nullable underlyingError);
FOUNDATION_EXPORT NSString *XMReaderHTMLStringByEscaping(NSString *string);
FOUNDATION_EXPORT NSString *XMReaderXMLLocalName(NSString *qualifiedName);
FOUNDATION_EXPORT NSURL * _Nullable XMReaderSafeChildURL(NSURL *rootURL, NSString *relativePath);
FOUNDATION_EXPORT BOOL XMReaderEnsureDirectory(
    NSURL *URL, NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL XMReaderWriteHTML(NSString *body,
                                         NSString *title,
                                         NSURL *URL,
                                         NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT NSString * _Nullable XMReaderCopyFileAndSHA256(
    NSURL *sourceURL,
    NSURL *destinationURL,
    unsigned long long maximumBytes,
    NSProgress * _Nullable progress,
    NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT NSString *XMReaderFirstHTMLHeading(NSData *data);
FOUNDATION_EXPORT NSString *XMReaderLimitedString(NSString * _Nullable string,
                                                  NSUInteger maximumLength);
FOUNDATION_EXPORT NSString *XMReaderHexColor(UIColor *color);
FOUNDATION_EXPORT NSString *XMReaderSanitizedFileName(NSString *name);
FOUNDATION_EXPORT BOOL XMReaderFileIsSafeImageAtURL(NSURL *URL);
FOUNDATION_EXPORT BOOL XMReaderSanitizeHTMLAtURL(NSURL *URL,
                                                 NSURL *allowedRootURL,
                                                 NSError * _Nullable * _Nullable error);

NS_ASSUME_NONNULL_END
