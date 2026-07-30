#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface XMXMLNode : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *attributes;
@property (nonatomic, strong) NSMutableArray<XMXMLNode *> *children;
@property (nonatomic, strong) NSMutableString *mutableText;
@property (nonatomic, readonly) NSString *text;
- (nullable XMXMLNode *)firstChildNamed:(NSString *)name;
- (NSArray<XMXMLNode *> *)childrenNamed:(NSString *)name;
- (NSArray<XMXMLNode *> *)descendantsNamed:(NSString *)name;
@end

@interface XMXMLDocument : NSObject
@property (nonatomic, strong, readonly, nullable) XMXMLNode *root;
+ (BOOL)validateXMLData:(nullable NSData *)data
                  error:(NSError * _Nullable * _Nullable)error;
+ (nullable instancetype)documentWithData:(nullable NSData *)data
                                    error:(NSError * _Nullable * _Nullable)error;
@end

NS_ASSUME_NONNULL_END
