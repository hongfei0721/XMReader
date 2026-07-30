#import "XMReadingProgressStore.h"
#import "XMReadingPosition.h"

static NSString *const XMReadingPositionsDefaultsKey = @"com.hongfei.XMReader.positions";

@implementation XMReadingProgressStore

+ (XMReadingPosition *)positionForBookIdentifier:(NSString *)bookIdentifier {
    if (![bookIdentifier isKindOfClass:NSString.class] ||
        bookIdentifier.length == 0 || bookIdentifier.length > 1024) {
        return nil;
    }
    NSDictionary *positions = [NSUserDefaults.standardUserDefaults dictionaryForKey:XMReadingPositionsDefaultsKey];
    NSData *data = positions[bookIdentifier];
    if (![data isKindOfClass:NSData.class] || data.length > 64 * 1024) return nil;
    XMReadingPosition *position = nil;
    @try {
        position = [NSKeyedUnarchiver unarchivedObjectOfClass:XMReadingPosition.class
                                                     fromData:data
                                                        error:nil];
    } @catch (__unused NSException *exception) {
        return nil;
    }
    return [position.bookIdentifier isEqualToString:bookIdentifier] ? position : nil;
}

+ (void)savePosition:(XMReadingPosition *)position {
    if (![position isKindOfClass:XMReadingPosition.class] ||
        position.bookIdentifier.length == 0 || position.bookIdentifier.length > 1024) {
        return;
    }
    NSError *error = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:position
                                        requiringSecureCoding:YES
                                                        error:&error];
    if (!data || error || data.length > 64 * 1024) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *positions =
        [[defaults dictionaryForKey:XMReadingPositionsDefaultsKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (!positions[position.bookIdentifier]) {
        NSArray<NSString *> *keys =
            [[positions allKeys] sortedArrayUsingSelector:@selector(compare:)];
        NSUInteger removeCount = positions.count >= 500 ? positions.count - 499 : 0;
        for (NSUInteger index = 0; index < removeCount; index++) {
            [positions removeObjectForKey:keys[index]];
        }
    }
    positions[position.bookIdentifier] = data;
    [defaults setObject:positions forKey:XMReadingPositionsDefaultsKey];
}

@end
