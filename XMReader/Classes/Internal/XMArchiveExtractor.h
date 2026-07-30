#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface XMArchiveLimits : NSObject
@property (nonatomic, assign) NSUInteger maximumEntryCount;
@property (nonatomic, assign) NSUInteger maximumEntryBytes;
@property (nonatomic, assign) NSUInteger maximumTotalBytes;
@property (nonatomic, assign) NSUInteger maximumArchiveBytes;
+ (instancetype)defaultLimits;
@end

@interface XMArchiveExtractor : NSObject

+ (BOOL)extractArchiveAtURL:(NSURL *)archiveURL
             toDirectoryURL:(NSURL *)directoryURL
                     limits:(XMArchiveLimits *)limits
                   progress:(nullable NSProgress *)progress
                      error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
