#import "XMArchiveExtractor.h"
#import "XMReaderUtilities.h"
#import <DTFoundation/DTZipArchive.h>
#import <CoreFoundation/CoreFoundation.h>
#include <limits.h>
#include <stdint.h>
#include <string.h>
#include <sys/stat.h>
#include <zlib.h>

static uint16_t XMReadLittleEndian16(const unsigned char *bytes) {
    return (uint16_t)(bytes[0] | ((uint16_t)bytes[1] << 8));
}

static uint32_t XMReadLittleEndian32(const unsigned char *bytes) {
    return (uint32_t)(bytes[0] | ((uint32_t)bytes[1] << 8) |
                      ((uint32_t)bytes[2] << 16) | ((uint32_t)bytes[3] << 24));
}

@interface XMArchiveEntry : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong) NSURL *targetURL;
@property (nonatomic, assign) uint16_t method;
@property (nonatomic, assign) uint32_t CRC32;
@property (nonatomic, assign) uint32_t compressedSize;
@property (nonatomic, assign) uint32_t uncompressedSize;
@property (nonatomic, assign) uint64_t dataOffset;
@property (nonatomic, assign, getter=isDirectory) BOOL directory;
@end

@implementation XMArchiveEntry
@end

static NSString *XMArchiveCanonicalTargetKey(NSURL *URL) {
    return URL.URLByStandardizingPath.path.precomposedStringWithCanonicalMapping.lowercaseString;
}

static BOOL XMArchivePreflight(NSURL *archiveURL,
                               NSURL *directoryURL,
                               XMArchiveLimits *limits,
                               NSData **mappedArchiveData,
                               NSArray<XMArchiveEntry *> **validatedEntries,
                               NSError **error) {
    NSData *archiveData = [NSData dataWithContentsOfURL:archiveURL
                                                options:NSDataReadingMappedIfSafe
                                                  error:error];
    if (!archiveData) return NO;
    if (archiveData.length > limits.maximumArchiveBytes) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit, @"The ZIP container exceeds the input-size limit.", nil);
        return NO;
    }
    if (archiveData.length < 22) {
        if (error) *error = XMReaderMakeError(XMReaderErrorInvalidArchive,
                                               @"The ZIP container is too short.", nil);
        return NO;
    }
    const unsigned char *bytes = archiveData.bytes;
    NSUInteger minimumOffset = archiveData.length > 65557 ? archiveData.length - 65557 : 0;
    NSUInteger EOCDOffset = NSNotFound;
    for (NSUInteger offset = archiveData.length - 22; ; offset--) {
        if (bytes[offset] == 0x50 && bytes[offset + 1] == 0x4b &&
            bytes[offset + 2] == 0x05 && bytes[offset + 3] == 0x06) {
            EOCDOffset = offset;
            break;
        }
        if (offset == minimumOffset) break;
    }
    if (EOCDOffset == NSNotFound) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidArchive, @"The ZIP end-of-central-directory record is missing.", nil);
        return NO;
    }

    uint16_t diskNumber = XMReadLittleEndian16(bytes + EOCDOffset + 4);
    uint16_t centralDisk = XMReadLittleEndian16(bytes + EOCDOffset + 6);
    uint16_t diskEntryCount = XMReadLittleEndian16(bytes + EOCDOffset + 8);
    uint16_t entryCount = XMReadLittleEndian16(bytes + EOCDOffset + 10);
    uint32_t centralSize = XMReadLittleEndian32(bytes + EOCDOffset + 12);
    uint32_t centralOffset = XMReadLittleEndian32(bytes + EOCDOffset + 16);
    uint16_t EOCDCommentLength = XMReadLittleEndian16(bytes + EOCDOffset + 20);
    if (entryCount == UINT16_MAX || centralSize == UINT32_MAX || centralOffset == UINT32_MAX) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorUnsupportedFormat, @"ZIP64 EPUB/DOCX containers are not supported.", nil);
        return NO;
    }
    if (diskNumber != 0 || centralDisk != 0 || diskEntryCount != entryCount) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorUnsupportedFormat, @"Multi-disk ZIP containers are not supported.", nil);
        return NO;
    }
    if (entryCount == 0 || entryCount > limits.maximumEntryCount ||
        (uint64_t)centralOffset + centralSize > EOCDOffset ||
        (uint64_t)EOCDOffset + 22 + EOCDCommentLength != archiveData.length) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidArchive, @"The ZIP central directory exceeds safety limits.", nil);
        return NO;
    }

    NSUInteger offset = centralOffset;
    uint64_t totalBytes = 0;
    NSMutableSet<NSString *> *targetKeys = [NSMutableSet setWithCapacity:entryCount];
    NSMutableArray<XMArchiveEntry *> *entries = [NSMutableArray arrayWithCapacity:entryCount];
    for (NSUInteger index = 0; index < entryCount; index++) {
        if ((uint64_t)offset + 46 > archiveData.length ||
            bytes[offset] != 0x50 || bytes[offset + 1] != 0x4b ||
            bytes[offset + 2] != 0x01 || bytes[offset + 3] != 0x02) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorInvalidArchive, @"The ZIP central directory is malformed.", nil);
            return NO;
        }
        uint16_t versionMadeBy = XMReadLittleEndian16(bytes + offset + 4);
        uint16_t flags = XMReadLittleEndian16(bytes + offset + 8);
        uint16_t method = XMReadLittleEndian16(bytes + offset + 10);
        uint32_t CRC32 = XMReadLittleEndian32(bytes + offset + 16);
        uint32_t compressedSize = XMReadLittleEndian32(bytes + offset + 20);
        uint32_t uncompressedSize = XMReadLittleEndian32(bytes + offset + 24);
        uint16_t nameLength = XMReadLittleEndian16(bytes + offset + 28);
        uint16_t extraLength = XMReadLittleEndian16(bytes + offset + 30);
        uint16_t commentLength = XMReadLittleEndian16(bytes + offset + 32);
        uint32_t externalAttributes = XMReadLittleEndian32(bytes + offset + 38);
        uint32_t localHeaderOffset = XMReadLittleEndian32(bytes + offset + 42);
        uint64_t recordLength = 46ULL + nameLength + extraLength + commentLength;
        if ((uint64_t)offset + recordLength > archiveData.length || nameLength == 0) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorInvalidArchive, @"A ZIP entry has invalid metadata.", nil);
            return NO;
        }

        NSData *nameData = [archiveData subdataWithRange:NSMakeRange(offset + 46, nameLength)];
        NSString *name = [[NSString alloc] initWithData:nameData encoding:NSUTF8StringEncoding];
        if (!name) {
            NSStringEncoding DOSLatinUS =
                CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingDOSLatinUS);
            name = [[NSString alloc] initWithData:nameData encoding:DOSLatinUS];
        }
        BOOL UNIXOrigin = (versionMadeBy >> 8) == 3;
        mode_t mode = (mode_t)(externalAttributes >> 16);
        BOOL symbolicLink = UNIXOrigin && ((mode & S_IFMT) == S_IFLNK);
        BOOL directory = [name hasSuffix:@"/"] ||
            (UNIXOrigin && ((mode & S_IFMT) == S_IFDIR)) || (externalAttributes & 0x10) != 0;
        if (directory && (uncompressedSize != 0 || CRC32 != 0 || compressedSize > 64)) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorInvalidArchive, @"A ZIP directory entry contains unexpected data.", nil);
            return NO;
        }
        NSURL *targetURL = name ? XMReaderSafeChildURL(directoryURL, name) : nil;
        NSString *targetKey = targetURL ? XMArchiveCanonicalTargetKey(targetURL) : nil;
        if (!targetURL || targetKey.length == 0 || symbolicLink ||
            [targetKeys containsObject:targetKey]) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorUnsafeArchive,
                @"The ZIP contains an unsafe, duplicate, or symbolic-link path.", nil);
            return NO;
        }
        [targetKeys addObject:targetKey];
        if ((flags & 1) != 0) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorEncryptedDocument, @"Encrypted ZIP entries are not supported.", nil);
            return NO;
        }
        if (method != 0 && method != 8) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorUnsupportedFormat, @"The ZIP uses an unsupported compression method.", nil);
            return NO;
        }
        BOOL excessiveRatio = uncompressedSize > 1024 * 1024 &&
            (compressedSize == 0 || (uint64_t)uncompressedSize > (uint64_t)compressedSize * 1000);
        totalBytes += uncompressedSize;
        if (uncompressedSize > limits.maximumEntryBytes ||
            totalBytes > limits.maximumTotalBytes || excessiveRatio) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorResourceLimit, @"The ZIP entry exceeds decompression safety limits.", nil);
            return NO;
        }
        if ((method == 0 && compressedSize != uncompressedSize) ||
            (uint64_t)localHeaderOffset + 30 > centralOffset ||
            bytes[localHeaderOffset] != 0x50 || bytes[localHeaderOffset + 1] != 0x4b ||
            bytes[localHeaderOffset + 2] != 0x03 || bytes[localHeaderOffset + 3] != 0x04) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorInvalidArchive, @"A ZIP local file header is inconsistent.", nil);
            return NO;
        }
        uint16_t localFlags = XMReadLittleEndian16(bytes + localHeaderOffset + 6);
        uint16_t localMethod = XMReadLittleEndian16(bytes + localHeaderOffset + 8);
        uint32_t localCRC32 = XMReadLittleEndian32(bytes + localHeaderOffset + 14);
        uint32_t localCompressedSize = XMReadLittleEndian32(bytes + localHeaderOffset + 18);
        uint32_t localUncompressedSize = XMReadLittleEndian32(bytes + localHeaderOffset + 22);
        uint16_t localNameLength = XMReadLittleEndian16(bytes + localHeaderOffset + 26);
        uint16_t localExtraLength = XMReadLittleEndian16(bytes + localHeaderOffset + 28);
        uint64_t dataOffset = (uint64_t)localHeaderOffset + 30 + localNameLength + localExtraLength;
        BOOL localSizesDisagree = (flags & 8) == 0 &&
            (localCRC32 != CRC32 || localCompressedSize != compressedSize ||
             localUncompressedSize != uncompressedSize);
        if (localMethod != method || localFlags != flags || localSizesDisagree ||
            localNameLength != nameLength || dataOffset + compressedSize > centralOffset ||
            memcmp(bytes + localHeaderOffset + 30, nameData.bytes, nameLength) != 0) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorInvalidArchive,
                @"A ZIP entry disagrees with its central-directory record.", nil);
            return NO;
        }

        XMArchiveEntry *entry = [[XMArchiveEntry alloc] init];
        entry.name = name;
        entry.targetURL = targetURL;
        entry.method = method;
        entry.CRC32 = CRC32;
        entry.compressedSize = compressedSize;
        entry.uncompressedSize = uncompressedSize;
        entry.dataOffset = dataOffset;
        entry.directory = directory;
        [entries addObject:entry];
        offset += (NSUInteger)recordLength;
    }
    if ((uint64_t)offset != (uint64_t)centralOffset + centralSize) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidArchive, @"The ZIP central-directory size is inconsistent.", nil);
        return NO;
    }
    if (mappedArchiveData) *mappedArchiveData = archiveData;
    if (validatedEntries) *validatedEntries = entries;
    return YES;
}

static BOOL XMArchiveWriteBytes(NSOutputStream *stream,
                                const unsigned char *bytes,
                                NSUInteger length,
                                NSError **error) {
    NSUInteger offset = 0;
    while (offset < length) {
        NSInteger written = [stream write:bytes + offset maxLength:length - offset];
        if (written <= 0) {
            if (error) *error = stream.streamError ?: XMReaderMakeError(
                XMReaderErrorFileUnavailable, @"An extracted file could not be written.", nil);
            return NO;
        }
        offset += (NSUInteger)written;
    }
    return YES;
}

static BOOL XMArchiveExtractEntry(XMArchiveEntry *entry,
                                  NSData *archiveData,
                                  NSProgress *progress,
                                  NSError **error) {
    if (entry.isDirectory) return XMReaderEnsureDirectory(entry.targetURL, error);
    if (!XMReaderEnsureDirectory(entry.targetURL.URLByDeletingLastPathComponent, error)) return NO;

    NSOutputStream *output = [NSOutputStream outputStreamToFileAtPath:entry.targetURL.path append:NO];
    [output open];
    if (output.streamStatus == NSStreamStatusError) {
        if (error) *error = output.streamError ?: XMReaderMakeError(
            XMReaderErrorFileUnavailable, @"An extracted file could not be opened.", nil);
        [output close];
        [[NSFileManager defaultManager] removeItemAtURL:entry.targetURL error:nil];
        return NO;
    }

    const unsigned char *source = archiveData.bytes;
    uLong CRC = crc32(0L, Z_NULL, 0);
    uint64_t producedTotal = 0;
    BOOL success = YES;
    if (entry.method == 0) {
        uint64_t remaining = entry.compressedSize;
        uint64_t sourceOffset = entry.dataOffset;
        while (remaining > 0 && success) {
            if (progress.cancelled) {
                if (error) *error = XMReaderMakeError(
                    XMReaderErrorCancelled, @"Archive extraction was cancelled.", nil);
                success = NO;
                break;
            }
            NSUInteger chunkLength = (NSUInteger)MIN(remaining, 64 * 1024);
            success = XMArchiveWriteBytes(output, source + sourceOffset, chunkLength, error);
            if (!success) break;
            CRC = crc32(CRC, source + sourceOffset, (uInt)chunkLength);
            producedTotal += chunkLength;
            sourceOffset += chunkLength;
            remaining -= chunkLength;
            progress.completedUnitCount += (int64_t)chunkLength;
        }
    } else {
        z_stream stream;
        memset(&stream, 0, sizeof(stream));
        int status = inflateInit2(&stream, -MAX_WBITS);
        if (status != Z_OK) {
            if (error) *error = XMReaderMakeError(
                XMReaderErrorInvalidArchive, @"The ZIP inflater could not be initialized.", nil);
            success = NO;
        } else {
            uint64_t consumed = 0;
            unsigned char outputBuffer[64 * 1024];
            while (success) {
                if (progress.cancelled) {
                    if (error) *error = XMReaderMakeError(
                        XMReaderErrorCancelled, @"Archive extraction was cancelled.", nil);
                    success = NO;
                    break;
                }
                if (stream.avail_in == 0 && consumed < entry.compressedSize) {
                    uInt inputLength =
                        (uInt)MIN((uint64_t)(64 * 1024), entry.compressedSize - consumed);
                    stream.next_in = (Bytef *)(source + entry.dataOffset + consumed);
                    stream.avail_in = inputLength;
                    consumed += inputLength;
                }
                stream.next_out = outputBuffer;
                stream.avail_out = (uInt)sizeof(outputBuffer);
                status = inflate(&stream, Z_NO_FLUSH);
                NSUInteger produced = sizeof(outputBuffer) - stream.avail_out;
                if (produced > 0) {
                    producedTotal += produced;
                    if (producedTotal > entry.uncompressedSize) {
                        if (error) *error = XMReaderMakeError(
                            XMReaderErrorResourceLimit,
                            @"A ZIP entry expanded beyond its declared size.", nil);
                        success = NO;
                        break;
                    }
                    CRC = crc32(CRC, outputBuffer, (uInt)produced);
                    success = XMArchiveWriteBytes(output, outputBuffer, produced, error);
                    progress.completedUnitCount += success ? (int64_t)produced : 0;
                }
                if (status == Z_STREAM_END) break;
                if (status != Z_OK ||
                    (produced == 0 && stream.avail_in == 0 && consumed == entry.compressedSize)) {
                    if (error) *error = XMReaderMakeError(
                        XMReaderErrorInvalidArchive, @"A ZIP deflate stream is truncated or corrupt.", nil);
                    success = NO;
                    break;
                }
            }
            if (success && (status != Z_STREAM_END || stream.total_in != entry.compressedSize)) {
                if (error) *error = XMReaderMakeError(
                    XMReaderErrorInvalidArchive, @"A ZIP entry has trailing or incomplete compressed data.", nil);
                success = NO;
            }
            inflateEnd(&stream);
        }
    }
    [output close];
    if (success && (producedTotal != entry.uncompressedSize || (uint32_t)CRC != entry.CRC32)) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidArchive, @"A ZIP entry failed its size or CRC check.", nil);
        success = NO;
    }
    if (!success) {
        [[NSFileManager defaultManager] removeItemAtURL:entry.targetURL error:nil];
    }
    return success;
}

@implementation XMArchiveLimits

+ (instancetype)defaultLimits {
    XMArchiveLimits *limits = [[self alloc] init];
    limits.maximumEntryCount = 10000;
    limits.maximumEntryBytes = 64 * 1024 * 1024;
    limits.maximumTotalBytes = 256 * 1024 * 1024;
    limits.maximumArchiveBytes = 256 * 1024 * 1024;
    return limits;
}

@end

@implementation XMArchiveExtractor

+ (BOOL)extractArchiveAtURL:(NSURL *)archiveURL
             toDirectoryURL:(NSURL *)directoryURL
                     limits:(XMArchiveLimits *)limits
                   progress:(NSProgress *)progress
                      error:(NSError **)error {
    if (!archiveURL.isFileURL || !directoryURL.isFileURL) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidArchive, @"Archive URLs must be local files.", nil);
        return NO;
    }
    if (!limits) limits = XMArchiveLimits.defaultLimits;
    NSError *attributesError = nil;
    NSDictionary *attributes =
        [[NSFileManager defaultManager] attributesOfItemAtPath:archiveURL.path error:&attributesError];
    if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular]) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorFileUnavailable, @"The ZIP source is not a regular file.", attributesError);
        return NO;
    }
    if ([attributes fileSize] > limits.maximumArchiveBytes) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit, @"The ZIP container exceeds the input-size limit.", nil);
        return NO;
    }
    NSData *archiveData = nil;
    NSArray<XMArchiveEntry *> *entries = nil;
    if (!XMArchivePreflight(
            archiveURL, directoryURL, limits, &archiveData, &entries, error)) {
        return NO;
    }
    if (!XMReaderEnsureDirectory(directoryURL, error)) return NO;

    // Keep the DTFoundation adapter active for compatibility with the declared
    // dependency. Security validation and bounded extraction are performed by
    // the preflight and streaming code in this file.
    DTZipArchive *archive = [DTZipArchive archiveAtPath:archiveURL.path];
    if (!archive) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidArchive, @"DTFoundation could not open the ZIP container.", nil);
        return NO;
    }
    for (XMArchiveEntry *entry in entries) {
        if (!XMArchiveExtractEntry(entry, archiveData, progress, error)) return NO;
    }
    return YES;
}

@end
