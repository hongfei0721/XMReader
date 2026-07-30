#import "XMChapter.h"
#import "XMChapter+Internal.h"

@implementation XMChapter

+ (BOOL)supportsSecureCoding {
    return YES;
}

- (instancetype)xm_initWithIdentifier:(NSString *)identifier
                                title:(NSString *)title
                          contentKind:(XMChapterContentKind)contentKind
                           contentURL:(NSURL *)contentURL
                         PDFPageIndex:(NSUInteger)PDFPageIndex
              estimatedCharacterCount:(NSUInteger)estimatedCharacterCount
                         nestingLevel:(NSUInteger)nestingLevel {
    self = [super init];
    if (self) {
        _identifier = [identifier copy];
        _title = [title copy];
        _contentKind = contentKind;
        _contentURL = contentURL;
        _PDFPageIndex = PDFPageIndex;
        _estimatedCharacterCount = estimatedCharacterCount;
        _nestingLevel = nestingLevel;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    return [self xm_initWithIdentifier:[coder decodeObjectOfClass:NSString.class forKey:@"identifier"] ?: @""
                                 title:[coder decodeObjectOfClass:NSString.class forKey:@"title"] ?: @""
                           contentKind:[coder decodeIntegerForKey:@"contentKind"]
                            contentURL:[coder decodeObjectOfClass:NSURL.class forKey:@"contentURL"]
                          PDFPageIndex:[coder decodeIntegerForKey:@"PDFPageIndex"]
               estimatedCharacterCount:[coder decodeIntegerForKey:@"estimatedCharacterCount"]
                          nestingLevel:[coder decodeIntegerForKey:@"nestingLevel"]];
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:self.identifier forKey:@"identifier"];
    [coder encodeObject:self.title forKey:@"title"];
    [coder encodeInteger:self.contentKind forKey:@"contentKind"];
    [coder encodeObject:self.contentURL forKey:@"contentURL"];
    [coder encodeInteger:self.PDFPageIndex forKey:@"PDFPageIndex"];
    [coder encodeInteger:self.estimatedCharacterCount forKey:@"estimatedCharacterCount"];
    [coder encodeInteger:self.nestingLevel forKey:@"nestingLevel"];
}

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

@end
