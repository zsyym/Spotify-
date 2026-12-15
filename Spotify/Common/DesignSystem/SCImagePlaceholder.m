#import "SCImagePlaceholder.h"
#import "SCColor.h"

@implementation SCImagePlaceholder

#pragma mark - Public Methods

+ (UIImage *)artworkPlaceholder {
    static UIImage *placeholder;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGSize size = CGSizeMake(120, 120);
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
        placeholder = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            NSArray *colors =
                @[ (id)[SCColor colorWithHex:0x28282D].CGColor, (id)[SCColor colorWithHex:0x1A1A1D].CGColor ];
            CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
            CGContextDrawLinearGradient(
                context.CGContext, gradient, CGPointZero, CGPointMake(size.width, size.height), 0);
            CGGradientRelease(gradient);
            CGColorSpaceRelease(space);

            UIImageSymbolConfiguration *config =
                [UIImageSymbolConfiguration configurationWithPointSize:34 weight:UIImageSymbolWeightMedium];
            UIImage *note = [[UIImage systemImageNamed:@"music.note" withConfiguration:config]
                imageWithTintColor:[UIColor colorWithWhite:1.0 alpha:0.24]
                     renderingMode:UIImageRenderingModeAlwaysOriginal];
            CGSize iconSize = note.size;
            CGRect iconRect = (CGRect){
                CGPointMake((size.width - iconSize.width) * 0.5, (size.height - iconSize.height) * 0.5), iconSize};
            [note drawInRect:iconRect];
        }];
    });
    return placeholder;
}

@end
