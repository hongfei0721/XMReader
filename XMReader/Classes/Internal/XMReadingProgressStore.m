#import "XMReadingProgressStore.h"
#import "XMReadingPosition.h"

static NSString *const XMReadingPositionsDefaultsKey = @"com.hongfei.XMReader.positions";

@implementation XMReadingProgressStore

+ (XMReadingPosition *)positionForBookIdentifier:(NSString *)bookIdentifier {
    NSDictionary *positions = [NSUserDefaults.standardUserDefaults dictionaryForKey:XMReadingPositionsDefaultsKey];
    NSData *data = positions[bookIdentifier];
    if (![data isKindOfClass:NSData.class]) return nil;
    return [NSKeyedUnarchiver unarchivedObjectOfClass:XMReadingPosition.class fromData:data error:nil];
}

+ (void)savePosition:(XMReadingPosition *)position {
    NSError *error = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:position
                                        requiringSecureCoding:YES
                                                        error:&error];
    if (!data || error) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *positions =
        [[defaults dictionaryForKey:XMReadingPositionsDefaultsKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    positions[position.bookIdentifier] = data;
    [defaults setObject:positions forKey:XMReadingPositionsDefaultsKey];
}

@end
