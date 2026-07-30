#import "XMBook.h"
#import "XMBook+Internal.h"
#import "XMChapter.h"

@implementation XMBook

+ (BOOL)supportsSecureCoding {
    return YES;
}

- (instancetype)xm_initWithIdentifier:(NSString *)identifier
                                title:(NSString *)title
                              authors:(NSArray<NSString *> *)authors
                               format:(XMDocumentFormat)format
                            sourceURL:(NSURL *)sourceURL
                             coverURL:(NSURL *)coverURL
                             chapters:(NSArray<XMChapter *> *)chapters
                             metadata:(NSDictionary<NSString *,NSString *> *)metadata
                            pageCount:(NSUInteger)pageCount {
    self = [super init];
    if (self) {
        _identifier = [identifier copy];
        _title = [title copy];
        _authors = [authors copy];
        _format = format;
        _sourceURL = sourceURL;
        _coverURL = coverURL;
        _chapters = [chapters copy];
        _metadata = [metadata copy];
        _pageCount = pageCount;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    NSSet *chapterClasses = [NSSet setWithObjects:NSArray.class, XMChapter.class, nil];
    NSSet *stringClasses = [NSSet setWithObjects:NSArray.class, NSString.class, nil];
    NSSet *dictionaryClasses = [NSSet setWithObjects:NSDictionary.class, NSString.class, nil];
    return [self xm_initWithIdentifier:[coder decodeObjectOfClass:NSString.class forKey:@"identifier"] ?: @""
                                 title:[coder decodeObjectOfClass:NSString.class forKey:@"title"] ?: @""
                               authors:[coder decodeObjectOfClasses:stringClasses forKey:@"authors"] ?: @[]
                                format:[coder decodeIntegerForKey:@"format"]
                             sourceURL:[coder decodeObjectOfClass:NSURL.class forKey:@"sourceURL"] ?: [NSURL fileURLWithPath:@"/"]
                              coverURL:[coder decodeObjectOfClass:NSURL.class forKey:@"coverURL"]
                              chapters:[coder decodeObjectOfClasses:chapterClasses forKey:@"chapters"] ?: @[]
                              metadata:[coder decodeObjectOfClasses:dictionaryClasses forKey:@"metadata"] ?: @{}
                             pageCount:[coder decodeIntegerForKey:@"pageCount"]];
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:self.identifier forKey:@"identifier"];
    [coder encodeObject:self.title forKey:@"title"];
    [coder encodeObject:self.authors forKey:@"authors"];
    [coder encodeInteger:self.format forKey:@"format"];
    [coder encodeObject:self.sourceURL forKey:@"sourceURL"];
    [coder encodeObject:self.coverURL forKey:@"coverURL"];
    [coder encodeObject:self.chapters forKey:@"chapters"];
    [coder encodeObject:self.metadata forKey:@"metadata"];
    [coder encodeInteger:self.pageCount forKey:@"pageCount"];
}

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

@end
