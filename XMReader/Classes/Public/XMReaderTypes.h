#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, XMDocumentFormat) {
    XMDocumentFormatUnknown = 0,
    XMDocumentFormatEPUB,
    XMDocumentFormatTXT,
    XMDocumentFormatDOCX,
    XMDocumentFormatPDF,
    XMDocumentFormatMOBI,
    XMDocumentFormatAZW3,
};

typedef NS_ENUM(NSUInteger, XMChapterContentKind) {
    XMChapterContentKindHTML = 0,
    XMChapterContentKindPDFPage,
};

typedef NS_ENUM(NSUInteger, XMReaderTheme) {
    XMReaderThemePaper = 0,
    XMReaderThemeSepia,
    XMReaderThemeNight,
};

typedef NS_ENUM(NSInteger, XMReaderErrorCode) {
    XMReaderErrorUnsupportedFormat = 1000,
    XMReaderErrorFileUnavailable,
    XMReaderErrorInvalidArchive,
    XMReaderErrorUnsafeArchive,
    XMReaderErrorInvalidDocument,
    XMReaderErrorEncryptedDocument,
    XMReaderErrorResourceLimit,
    XMReaderErrorCancelled,
    XMReaderErrorRendering,
};

FOUNDATION_EXPORT NSErrorDomain const XMReaderErrorDomain;
FOUNDATION_EXPORT NSString *XMDocumentFormatName(XMDocumentFormat format);

NS_ASSUME_NONNULL_END
