#import "XMMOBIParser.h"
#import "XMBook+Internal.h"
#import "XMChapter+Internal.h"
#import "XMReaderUtilities.h"
#import "XMXMLNode.h"
#include "../../Vendor/libmobi/mobi.h"
#include <string.h>

static NSString *XMMOBIString(char *value) {
    if (!value) return @"";
    NSString *string = [NSString stringWithUTF8String:value] ?: @"";
    free(value);
    return string;
}

static uint32_t XMMOBIReadBigEndian32(const unsigned char *bytes) {
    return ((uint32_t)bytes[0] << 24) | ((uint32_t)bytes[1] << 16) |
        ((uint32_t)bytes[2] << 8) | bytes[3];
}

static BOOL XMMOBIValidateResourceBudget(MOBIData *mobi,
                                         NSProgress *progress,
                                         NSError **error) {
    const NSUInteger maximumRecordCount = 20000;
    const NSUInteger maximumRecordBytes = 32 * 1024 * 1024;
    const NSUInteger maximumRawRecordBytes = 64 * 1024 * 1024;
    const NSUInteger maximumDecodedFontBytes = 8 * 1024 * 1024;
    const NSUInteger maximumDecodedFontsTotal = 32 * 1024 * 1024;
    if (!mobi->ph || mobi->ph->rec_count == 0 ||
        mobi->ph->rec_count > maximumRecordCount) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit, @"The MOBI/AZW3 record count exceeds safety limits.", nil);
        return NO;
    }
    NSUInteger recordCount = 0;
    NSUInteger rawBytes = 0;
    NSUInteger fontBytes = 0;
    for (MOBIPdbRecord *record = mobi->rec; record; record = record->next) {
        if (progress.cancelled) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorCancelled, @"MOBI/AZW3 import was cancelled.", nil);
            return NO;
        }
        recordCount += 1;
        if (record->size > 0 && !record->data) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorInvalidDocument,
                @"The MOBI/AZW3 record table contains missing data.", nil);
            return NO;
        }
        if (recordCount > maximumRecordCount || record->size > maximumRecordBytes ||
            record->size > maximumRawRecordBytes - rawBytes) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorResourceLimit, @"MOBI/AZW3 records exceed safety limits.", nil);
            return NO;
        }
        rawBytes += record->size;
        if (record->size >= 8 && memcmp(record->data, "FONT", 4) == 0) {
            uint32_t decodedSize = XMMOBIReadBigEndian32(record->data + 4);
            if (decodedSize == 0 || decodedSize > maximumDecodedFontBytes ||
                decodedSize > maximumDecodedFontsTotal - fontBytes) {
                if (error) *error = XMReaderMakeError(
                    XMReaderErrorResourceLimit,
                    @"Decoded MOBI/AZW3 fonts exceed the memory budget.", nil);
                return NO;
            }
            fontBytes += decodedSize;
        }
    }
    if (recordCount != mobi->ph->rec_count) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"The MOBI/AZW3 record table is inconsistent.", nil);
        return NO;
    }
    return YES;
}

static BOOL XMMOBIValidateIndexBudget(MOBIData *mobi,
                                      const uint32_t *indexValue,
                                      NSUInteger *indexRecordCount,
                                      NSUInteger *indexEntryCount,
                                      NSUInteger *indexTagSlotCount,
                                      NSError **error) {
    const NSUInteger maximumIndexRecordCount = 4096;
    const NSUInteger maximumIndexEntryCount = 200000;
    const NSUInteger maximumTagDefinitionCount = 64;
    const NSUInteger maximumIndexTagSlotCount = 1000000;
    if (!indexValue || *indexValue == MOBI_NOTSET) return YES;

    size_t offset = mobi_get_kf8offset(mobi);
    if ((size_t)*indexValue > SIZE_MAX - offset) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"A MOBI/AZW3 index offset overflows.", nil);
        return NO;
    }
    size_t recordNumber = (size_t)*indexValue + offset;
    if (!mobi->ph || recordNumber >= mobi->ph->rec_count) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"A MOBI/AZW3 index points outside the record table.", nil);
        return NO;
    }
    MOBIPdbRecord *record = mobi_get_record_by_seqnumber(mobi, recordNumber);
    if (!record || !record->data || record->size < 40 ||
        memcmp(record->data, "INDX", 4) != 0) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"A MOBI/AZW3 index record is invalid.", nil);
        return NO;
    }

    uint32_t headerLength = XMMOBIReadBigEndian32(record->data + 4);
    uint32_t followingRecordCount = XMMOBIReadBigEndian32(record->data + 24);
    uint32_t totalEntryCount = XMMOBIReadBigEndian32(record->data + 36);
    if (headerLength < 56 || headerLength > record->size ||
        record->size - headerLength < 12 ||
        memcmp(record->data + headerLength, "TAGX", 4) != 0 ||
        followingRecordCount > (size_t)mobi->ph->rec_count - recordNumber - 1) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"A MOBI/AZW3 index table is inconsistent.", nil);
        return NO;
    }

    uint32_t tagTableLength =
        XMMOBIReadBigEndian32(record->data + headerLength + 4);
    if (tagTableLength < 12 || tagTableLength > record->size - headerLength ||
        (tagTableLength - 12) % 4 != 0) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"A MOBI/AZW3 TAGX table is inconsistent.", nil);
        return NO;
    }
    NSUInteger tagDefinitionCount = (tagTableLength - 12) / 4;
    if (tagDefinitionCount > maximumTagDefinitionCount ||
        (tagDefinitionCount > 0 &&
         totalEntryCount > maximumIndexTagSlotCount / tagDefinitionCount)) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit,
            @"The MOBI/AZW3 index tags exceed the reconstruction budget.", nil);
        return NO;
    }
    NSUInteger tagSlotCost = (NSUInteger)totalEntryCount * tagDefinitionCount;
    NSUInteger recordCost = (NSUInteger)followingRecordCount + 1;
    if (recordCost > maximumIndexRecordCount - *indexRecordCount ||
        totalEntryCount > maximumIndexEntryCount - *indexEntryCount ||
        tagSlotCost > maximumIndexTagSlotCount - *indexTagSlotCount) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit,
            @"The MOBI/AZW3 indexes exceed the reconstruction budget.", nil);
        return NO;
    }
    *indexRecordCount += recordCost;
    *indexEntryCount += totalEntryCount;
    *indexTagSlotCount += tagSlotCost;
    return YES;
}

static BOOL XMMOBIValidateReconstructionBudget(MOBIData *mobi,
                                               size_t maximumTextSize,
                                               NSError **error) {
    const uint32_t maximumFlowSectionCount = 4096;
    if (!mobi->mh) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"The MOBI/AZW3 header is missing.", nil);
        return NO;
    }

    uint32_t sectionCount = mobi->mh->fdst_section_count
        ? *mobi->mh->fdst_section_count : 0;
    if (sectionCount > maximumFlowSectionCount) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit,
            @"The MOBI/AZW3 flow-section count exceeds safety limits.", nil);
        return NO;
    }
    if (sectionCount > 1) {
        size_t recordNumber = mobi_get_fdst_record_number(mobi);
        MOBIPdbRecord *record = recordNumber == MOBI_NOTSET
            ? NULL : mobi_get_record_by_seqnumber(mobi, recordNumber);
        if (!record || !record->data || record->size < 12) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorInvalidDocument,
                @"The MOBI/AZW3 FDST record is missing or truncated.", nil);
            return NO;
        }

        const unsigned char *bytes = record->data;
        uint32_t dataOffset = XMMOBIReadBigEndian32(bytes + 4);
        uint32_t declaredCount = XMMOBIReadBigEndian32(bytes + 8);
        if (memcmp(bytes, "FDST", 4) != 0 || dataOffset != 12 ||
            declaredCount != sectionCount) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorInvalidDocument, @"The MOBI/AZW3 FDST record is inconsistent.", nil);
            return NO;
        }
        if (declaredCount > maximumFlowSectionCount ||
            declaredCount > (record->size - 12) / 8) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorResourceLimit,
                @"The MOBI/AZW3 FDST table exceeds safety limits.", nil);
            return NO;
        }

        size_t reconstructedBytes = 0;
        for (uint32_t index = 0; index < declaredCount; index++) {
            const unsigned char *entry = bytes + 12 + ((size_t)index * 8);
            uint32_t start = XMMOBIReadBigEndian32(entry);
            uint32_t end = XMMOBIReadBigEndian32(entry + 4);
            if (end < start || end > maximumTextSize) {
                if (error) *error = XMReaderMakeError(
                    XMReaderErrorInvalidDocument,
                    @"The MOBI/AZW3 FDST section range is invalid.", nil);
                return NO;
            }
            size_t sectionLength = (size_t)end - start;
            if (sectionLength > maximumTextSize - reconstructedBytes) {
                if (error) *error = XMReaderMakeError(
                    XMReaderErrorResourceLimit,
                    @"The MOBI/AZW3 flow sections exceed the reconstruction budget.", nil);
                return NO;
            }
            reconstructedBytes += sectionLength;
        }
    }

    const uint32_t *indexValues[6];
    NSUInteger indexValueCount = 0;
    if (mobi_exists_skel_indx(mobi) && mobi_exists_frag_indx(mobi)) {
        indexValues[indexValueCount++] = mobi->mh->skeleton_index;
    }
    if (mobi_exists_frag_indx(mobi)) {
        indexValues[indexValueCount++] = mobi->mh->fragment_index;
    }
    if (mobi_exists_guide_indx(mobi)) {
        indexValues[indexValueCount++] = mobi->mh->guide_index;
    }
    if (mobi_exists_ncx(mobi)) {
        indexValues[indexValueCount++] = mobi->mh->ncx_index;
    }
    if (mobi_is_dictionary(mobi)) {
        indexValues[indexValueCount++] = mobi->mh->orth_index;
        if (mobi_exists_infl(mobi)) {
            indexValues[indexValueCount++] = mobi->mh->infl_index;
        }
    }
    NSUInteger indexRecordCount = 0;
    NSUInteger indexEntryCount = 0;
    NSUInteger indexTagSlotCount = 0;
    for (NSUInteger index = 0; index < indexValueCount; index++) {
        if (!XMMOBIValidateIndexBudget(mobi, indexValues[index],
                                       &indexRecordCount, &indexEntryCount,
                                       &indexTagSlotCount, error)) {
            return NO;
        }
    }
    return YES;
}

static BOOL XMMOBIWritePart(MOBIPart *part,
                            NSString *prefix,
                            NSURL *directoryURL,
                            NSURL **writtenURL,
                            NSError **error) {
    MOBIFileMeta metadata = mobi_get_filemeta_by_type(part->type);
    NSString *extension = metadata.extension[0] != '\0'
        ? [NSString stringWithUTF8String:metadata.extension] : nil;
    extension = extension ?: @"bin";
    if (extension.length == 0) extension = @"bin";
    NSString *fileName = [NSString stringWithFormat:@"%@%05zu.%@", prefix, part->uid, extension];
    NSURL *URL = [directoryURL URLByAppendingPathComponent:fileName];
    NSData *data = part->size > 0
        ? [NSData dataWithBytesNoCopy:part->data length:part->size freeWhenDone:NO]
        : NSData.data;
    if (![data writeToURL:URL options:NSDataWritingAtomic error:error]) return NO;
    if (writtenURL) *writtenURL = URL;
    return YES;
}

static BOOL XMMOBICollectNCXTitles(NSData *data,
                                  NSURL *directoryURL,
                                  NSMutableDictionary<NSString *, NSString *> *titlesByPath,
                                  NSError **error) {
    if (data.length > 8 * 1024 * 1024) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit, @"The MOBI/AZW3 NCX exceeds its safety limit.", nil);
        return NO;
    }
    NSError *parseError = nil;
    XMXMLDocument *document = [XMXMLDocument documentWithData:data error:&parseError];
    if (!document) {
        if ([parseError.domain isEqualToString:XMReaderErrorDomain] &&
            parseError.code == XMReaderErrorResourceLimit) {
            if (error) *error = parseError;
            return NO;
        }
        return YES; // NCX is optional; malformed navigation does not invalidate readable markup.
    }
    NSArray<XMXMLNode *> *navPoints = [document.root descendantsNamed:@"navpoint"];
    if (navPoints.count > 4096) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit, @"The MOBI/AZW3 NCX contains too many entries.", nil);
        return NO;
    }
    for (XMXMLNode *navPoint in navPoints) {
        NSString *source = [[navPoint descendantsNamed:@"content"] firstObject].attributes[@"src"];
        NSString *title = [[navPoint descendantsNamed:@"text"] firstObject].text;
        NSString *path = [[source componentsSeparatedByString:@"#"] firstObject];
        if (path.length > 8192 || title.length > 4096) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorResourceLimit, @"A MOBI/AZW3 NCX entry exceeds its safety limit.", nil);
            return NO;
        }
        if (path.length > 0 && title.length > 0) {
            NSURL *URL = XMReaderSafeChildURL(directoryURL, path);
            if (URL.path.length > 0) {
                if (!titlesByPath[URL.path] && titlesByPath.count >= 4096) {
                    if (error) *error = XMReaderMakeError(
                        XMReaderErrorResourceLimit,
                        @"The MOBI/AZW3 NCX contains too many unique targets.", nil);
                    return NO;
                }
                titlesByPath[URL.path] = XMReaderLimitedString(title, 1024);
            }
        }
    }
    return YES;
}

@implementation XMMOBIParser

- (XMDocumentFormat)format {
    return XMDocumentFormatMOBI;
}

- (XMBook *)parseDocumentAtURL:(NSURL *)sourceURL
                    identifier:(NSString *)identifier
                workDirectoryURL:(NSURL *)workDirectoryURL
                       progress:(NSProgress *)progress
                          error:(NSError **)error {
    if (progress.cancelled) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorCancelled, @"MOBI/AZW3 import was cancelled.", nil);
        return nil;
    }
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:sourceURL.path error:error];
    if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular]) {
        if (error && attributes) {
            *error = XMReaderMakeError(
                XMReaderErrorFileUnavailable,
                @"The MOBI/AZW3 source is not a regular file.", nil);
        }
        return nil;
    }
    unsigned long long sourceSize = [attributes fileSize];
    if (sourceSize > 64ULL * 1024ULL * 1024ULL) {
        if (error) *error = XMReaderMakeError(XMReaderErrorResourceLimit,
                                               @"MOBI/AZW3 files larger than 64 MB are rejected.", nil);
        return nil;
    }
    FILE *file = fopen(sourceURL.fileSystemRepresentation, "rb");
    if (!file) {
        if (error) *error = XMReaderMakeError(XMReaderErrorFileUnavailable,
                                               @"The MOBI/AZW3 file could not be opened.", nil);
        return nil;
    }
    MOBIData *mobi = mobi_init();
    if (!mobi) {
        fclose(file);
        if (error) *error = XMReaderMakeError(XMReaderErrorResourceLimit,
                                               @"libmobi could not allocate its document state.", nil);
        return nil;
    }
    MOBI_RET status = mobi_load_file(mobi, file);
    fclose(file);
    if (status != MOBI_SUCCESS) {
        mobi_free(mobi);
        if (error) *error = XMReaderMakeError(XMReaderErrorInvalidDocument,
                                               [NSString stringWithFormat:@"libmobi rejected the file (error %d).",
                                                status], nil);
        return nil;
    }
    if (mobi_is_encrypted(mobi)) {
        mobi_free(mobi);
        if (error) *error = XMReaderMakeError(XMReaderErrorEncryptedDocument,
                                               @"DRM-encrypted MOBI/AZW3 files are not supported.", nil);
        return nil;
    }
    if (mobi_is_replica(mobi)) {
        mobi_free(mobi);
        if (error) *error = XMReaderMakeError(XMReaderErrorUnsupportedFormat,
                                               @"Fixed-layout AZW4/Print Replica files are not supported.", nil);
        return nil;
    }
    if (!XMMOBIValidateResourceBudget(mobi, progress, error)) {
        mobi_free(mobi);
        return nil;
    }
    const size_t maximumRawTextBytes = 16 * 1024 * 1024;
    size_t maximumTextSize = mobi_get_text_maxsize(mobi);
    if (maximumTextSize == MOBI_NOTSET || maximumTextSize > maximumRawTextBytes) {
        mobi_free(mobi);
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit,
            @"The declared uncompressed MOBI/AZW3 text exceeds safety limits.", nil);
        return nil;
    }
    if (!XMMOBIValidateReconstructionBudget(mobi, maximumTextSize, error)) {
        mobi_free(mobi);
        return nil;
    }
    if (progress.cancelled) {
        mobi_free(mobi);
        if (error) *error = XMReaderMakeError(
            XMReaderErrorCancelled, @"MOBI/AZW3 import was cancelled.", nil);
        return nil;
    }
    MOBIRawml *rawml = mobi_init_rawml(mobi);
    if (!rawml) {
        mobi_free(mobi);
        if (error) *error = XMReaderMakeError(XMReaderErrorResourceLimit,
                                               @"libmobi could not allocate reconstructed content.", nil);
        return nil;
    }
    status = mobi_parse_rawml(rawml, mobi);
    if (status != MOBI_SUCCESS) {
        mobi_free_rawml(rawml);
        mobi_free(mobi);
        if (error) *error = XMReaderMakeError(XMReaderErrorInvalidDocument,
                                               [NSString stringWithFormat:
                                                @"MOBI/KF8 reconstruction failed (error %d).", status], nil);
        return nil;
    }

    NSURL *directoryURL = [workDirectoryURL URLByAppendingPathComponent:@"mobi" isDirectory:YES];
    if (!XMReaderEnsureDirectory(directoryURL, error)) {
        mobi_free_rawml(rawml);
        mobi_free(mobi);
        return nil;
    }
    NSString *title = XMReaderLimitedString(
        XMMOBIString(mobi_meta_get_title(mobi)), 1024);
    NSString *author = XMReaderLimitedString(
        XMMOBIString(mobi_meta_get_author(mobi)), 1024);
    NSString *language = XMReaderLimitedString(
        XMMOBIString(mobi_meta_get_language(mobi)), 128);
    if (title.length == 0) {
        title = XMReaderLimitedString(
            sourceURL.lastPathComponent.stringByDeletingPathExtension ?: @"Untitled", 1024);
    }

    const NSUInteger maximumPartCount = 20000;
    const NSUInteger maximumPartBytes = 32 * 1024 * 1024;
    const NSUInteger maximumTotalBytes = 128 * 1024 * 1024;
    __block NSUInteger partCount = 0;
    __block NSUInteger totalBytes = 0;
    NSMutableArray<NSDictionary *> *markupParts = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSString *> *titlesByPath = [NSMutableDictionary dictionary];
    __block NSURL *coverURL = nil;
    __block NSError *writeError = nil;

    BOOL (^validatePart)(MOBIPart *) = ^BOOL(MOBIPart *part) {
        partCount += 1;
        BOOL invalidData = part->size > 0 && part->data == NULL;
        BOOL exceedsTotal = part->size > maximumTotalBytes - totalBytes;
        if (partCount > maximumPartCount || part->size > maximumPartBytes ||
            exceedsTotal || invalidData || progress.cancelled) {
            writeError = progress.cancelled
                ? XMReaderMakeError(XMReaderErrorCancelled, @"MOBI/AZW3 import was cancelled.", nil)
                : XMReaderMakeError(XMReaderErrorResourceLimit,
                                    @"The reconstructed MOBI/AZW3 exceeds safety limits.", nil);
            return NO;
        }
        totalBytes += part->size;
        return YES;
    };

    for (MOBIPart *part = rawml->markup; part && !writeError; part = part->next) {
        if (!validatePart(part)) break;
        NSURL *URL = nil;
        if (!XMMOBIWritePart(part, @"part", directoryURL, &URL, &writeError)) break;
        MOBIFileMeta metadata = mobi_get_filemeta_by_type(part->type);
        if (metadata.type == T_HTML) {
            if (markupParts.count >= 4096) {
                writeError = XMReaderMakeError(
                    XMReaderErrorResourceLimit,
                    @"The MOBI/AZW3 contains too many markup chapters.", nil);
                break;
            }
            [markupParts addObject:@{@"url": URL, @"uid": @(part->uid), @"size": @(part->size)}];
        }
    }
    MOBIPart *flow = rawml->flow;
    if (flow) flow = flow->next; // The first flow entry is the combined raw HTML.
    for (MOBIPart *part = flow; part && !writeError; part = part->next) {
        if (!validatePart(part)) break;
        if (!XMMOBIWritePart(part, @"flow", directoryURL, NULL, &writeError)) break;
    }
    for (MOBIPart *part = rawml->resources; part && !writeError; part = part->next) {
        if (!validatePart(part)) break;
        NSURL *URL = nil;
        if (!XMMOBIWritePart(part, @"resource", directoryURL, &URL, &writeError)) break;
        if (part->type == T_NCX) {
            NSData *NCXData = part->size > 0
                ? [NSData dataWithBytesNoCopy:part->data
                                      length:part->size
                                freeWhenDone:NO]
                : NSData.data;
            if (!XMMOBICollectNCXTitles(
                    NCXData, directoryURL, titlesByPath, &writeError)) {
                break;
            }
        }
        if (!coverURL && (part->type == T_JPG || part->type == T_PNG ||
                          part->type == T_GIF || part->type == T_BMP)) {
            if (XMReaderFileIsSafeImageAtURL(URL)) coverURL = URL;
        }
    }
    if (writeError) {
        if (error) *error = writeError;
        mobi_free_rawml(rawml);
        mobi_free(mobi);
        return nil;
    }

    NSMutableArray<XMChapter *> *chapters = [NSMutableArray array];
    for (NSDictionary *item in markupParts) {
        if (progress.cancelled) {
            writeError = XMReaderMakeError(
                XMReaderErrorCancelled, @"MOBI/AZW3 import was cancelled.", nil);
            break;
        }
        if (!XMReaderSanitizeHTMLAtURL(item[@"url"], directoryURL, &writeError)) break;
    }
    if (writeError) {
        if (error) *error = writeError;
        mobi_free_rawml(rawml);
        mobi_free(mobi);
        return nil;
    }
    [markupParts enumerateObjectsUsingBlock:^(NSDictionary *item, NSUInteger index, BOOL *stop) {
        NSURL *URL = item[@"url"];
        NSData *data = [NSData dataWithContentsOfURL:URL options:NSDataReadingMappedIfSafe error:nil];
        NSString *chapterTitle = titlesByPath[URL.path];
        if (chapterTitle.length == 0) chapterTitle = XMReaderFirstHTMLHeading(data);
        if (chapterTitle.length == 0) {
            chapterTitle = markupParts.count == 1 ? title :
                [NSString stringWithFormat:@"第 %lu 章", (unsigned long)index + 1];
        }
        chapterTitle = XMReaderLimitedString(chapterTitle, 1024);
        [chapters addObject:[[XMChapter alloc]
            xm_initWithIdentifier:[NSString stringWithFormat:@"mobi-%@", item[@"uid"]]
                            title:chapterTitle
                      contentKind:XMChapterContentKindHTML
                       contentURL:URL
                     PDFPageIndex:0
          estimatedCharacterCount:[item[@"size"] unsignedIntegerValue]
                     nestingLevel:0]];
    }];
    BOOL isKF8 = mobi_is_kf8(mobi);
    NSString *libraryVersion = [NSString stringWithUTF8String:mobi_version()] ?: @"unknown";
    mobi_free_rawml(rawml);
    mobi_free(mobi);

    if (chapters.count == 0) {
        if (error) *error = XMReaderMakeError(XMReaderErrorInvalidDocument,
                                               @"The MOBI/AZW3 contains no reflowable HTML markup.", nil);
        return nil;
    }
    XMDocumentFormat format = [sourceURL.pathExtension.lowercaseString isEqualToString:@"azw3"]
        ? XMDocumentFormatAZW3 : XMDocumentFormatMOBI;
    NSMutableDictionary *metadata = [NSMutableDictionary dictionaryWithDictionary:@{
        @"engine": [@"libmobi " stringByAppendingString:libraryVersion],
        @"kindleFormat": isKF8 ? @"KF8" : @"MOBI7"
    }];
    if (language.length > 0) metadata[@"language"] = language;
    return [[XMBook alloc] xm_initWithIdentifier:identifier
                                           title:title
                                         authors:author.length > 0 ? @[author] : @[]
                                          format:format
                                       sourceURL:sourceURL
                                        coverURL:coverURL
                                        chapters:chapters
                                        metadata:metadata
                                       pageCount:0];
}

@end
