#import "XMReaderConfiguration.h"
#include <math.h>

@implementation XMReaderConfiguration

+ (instancetype)defaultConfiguration {
    return [[self alloc] init];
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _fontName = @"";
        _fontSize = 18.0;
        _lineHeightMultiple = 1.45;
        _contentInsets = UIEdgeInsetsMake(54.0, 24.0, 48.0, 24.0);
        _theme = XMReaderThemePaper;
        _remembersPosition = YES;
    }
    return self;
}

- (void)setFontName:(NSString *)fontName {
    if (![fontName isKindOfClass:NSString.class]) {
        _fontName = @"";
        return;
    }
    _fontName = fontName.length > 256
        ? [[fontName substringToIndex:256] copy] : [fontName copy];
}

- (void)setFontSize:(CGFloat)fontSize {
    _fontSize = isfinite((double)fontSize) ? MIN(MAX(fontSize, 8.0), 72.0) : 18.0;
}

- (void)setLineHeightMultiple:(CGFloat)lineHeightMultiple {
    _lineHeightMultiple = isfinite((double)lineHeightMultiple)
        ? MIN(MAX(lineHeightMultiple, 0.8), 3.0) : 1.45;
}

- (void)setContentInsets:(UIEdgeInsets)contentInsets {
    CGFloat values[] = {
        contentInsets.top, contentInsets.left, contentInsets.bottom, contentInsets.right
    };
    for (NSUInteger index = 0; index < sizeof(values) / sizeof(values[0]); index++) {
        if (!isfinite((double)values[index])) values[index] = 0;
        values[index] = MIN(MAX(values[index], 0.0), 512.0);
    }
    _contentInsets = UIEdgeInsetsMake(values[0], values[1], values[2], values[3]);
}

- (void)setTheme:(XMReaderTheme)theme {
    _theme = theme >= XMReaderThemePaper && theme <= XMReaderThemeNight
        ? theme : XMReaderThemePaper;
}

- (UIColor *)backgroundColor {
    switch (self.theme) {
        case XMReaderThemeSepia: return [UIColor colorWithRed:0.94 green:0.89 blue:0.76 alpha:1.0];
        case XMReaderThemeNight: return [UIColor colorWithRed:0.08 green:0.09 blue:0.11 alpha:1.0];
        case XMReaderThemePaper: return [UIColor colorWithRed:0.97 green:0.96 blue:0.92 alpha:1.0];
    }
    return [UIColor colorWithRed:0.97 green:0.96 blue:0.92 alpha:1.0];
}

- (UIColor *)textColor {
    return self.theme == XMReaderThemeNight
        ? [UIColor colorWithWhite:0.82 alpha:1.0]
        : [UIColor colorWithWhite:0.14 alpha:1.0];
}

- (UIColor *)secondaryTextColor {
    return self.theme == XMReaderThemeNight
        ? [UIColor colorWithWhite:0.58 alpha:1.0]
        : [UIColor colorWithWhite:0.42 alpha:1.0];
}

- (id)copyWithZone:(NSZone *)zone {
    XMReaderConfiguration *copy = [[[self class] allocWithZone:zone] init];
    copy.fontName = self.fontName;
    copy.fontSize = self.fontSize;
    copy.lineHeightMultiple = self.lineHeightMultiple;
    copy.contentInsets = self.contentInsets;
    copy.theme = self.theme;
    copy.remembersPosition = self.remembersPosition;
    return copy;
}

@end
