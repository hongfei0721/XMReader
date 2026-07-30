#import "XMReaderTypes.h"

NSErrorDomain const XMReaderErrorDomain = @"com.hongfei.XMReader";

NSString *XMDocumentFormatName(XMDocumentFormat format) {
    switch (format) {
        case XMDocumentFormatEPUB: return @"EPUB";
        case XMDocumentFormatTXT: return @"TXT";
        case XMDocumentFormatDOCX: return @"DOCX";
        case XMDocumentFormatPDF: return @"PDF";
        case XMDocumentFormatMOBI: return @"MOBI";
        case XMDocumentFormatAZW3: return @"AZW3";
        case XMDocumentFormatUnknown: return @"Unknown";
    }
    return @"Unknown";
}
