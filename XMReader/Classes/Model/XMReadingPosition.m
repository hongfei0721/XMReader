#import "XMReadingPosition.h"

@implementation XMReadingPosition

+ (BOOL)supportsSecureCoding {
    return YES;
}

- (instancetype)initWithBookIdentifier:(NSString *)bookIdentifier
                          chapterIndex:(NSUInteger)chapterIndex
                     characterLocation:(NSUInteger)characterLocation
                          PDFPageIndex:(NSUInteger)PDFPageIndex {
    self = [super init];
    if (self) {
        _bookIdentifier = [bookIdentifier isKindOfClass:NSString.class]
            ? [bookIdentifier copy] : @"";
        _chapterIndex = chapterIndex;
        _characterLocation = characterLocation;
        _PDFPageIndex = PDFPageIndex;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    return [self initWithBookIdentifier:[coder decodeObjectOfClass:NSString.class forKey:@"bookIdentifier"] ?: @""
                           chapterIndex:[coder decodeIntegerForKey:@"chapterIndex"]
                      characterLocation:[coder decodeIntegerForKey:@"characterLocation"]
                           PDFPageIndex:[coder decodeIntegerForKey:@"PDFPageIndex"]];
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:self.bookIdentifier forKey:@"bookIdentifier"];
    [coder encodeInteger:self.chapterIndex forKey:@"chapterIndex"];
    [coder encodeInteger:self.characterLocation forKey:@"characterLocation"];
    [coder encodeInteger:self.PDFPageIndex forKey:@"PDFPageIndex"];
}

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

@end
