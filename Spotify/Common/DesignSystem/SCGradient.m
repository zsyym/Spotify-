#import "SCGradient.h"
#import "SCAnimation.h"
#import "SCColor.h"
#import "SCMemoryCache.h"

@implementation SCGradient

#pragma mark - Public Methods

+ (UIColor *)defaultAmbientColor {
    return [SCColor colorWithHex:0x233036];
}

+ (void)extractAmbientColorFromImage:(nullable UIImage *)image
                            cacheKey:(nullable NSString *)cacheKey
                          completion:(SCAmbientColorCompletion)completion {
    if (!completion) {
        return;
    }
    if (!image) {
        completion([self defaultAmbientColor]);
        return;
    }
    SCMemoryCache<NSString *, UIColor *> *cache = [self colorCache];
    if (cacheKey.length) {
        UIColor *cached = [cache objectForKey:cacheKey];
        if (cached) {
            completion(cached);
            return;
        }
    }
    CGImageRef cgImage = image.CGImage;
    if (!cgImage) {
        completion([self defaultAmbientColor]);
        return;
    }
    CGImageRetain(cgImage);
    NSString *keyCopy = [cacheKey copy];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIColor *extracted = [self sampleAmbientColorFromCGImage:cgImage];
        CGImageRelease(cgImage);
        if (keyCopy.length) {
            [cache setObject:extracted forKey:keyCopy];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(extracted);
        });
    });
}

+ (void)clearColorCache {
    [[self colorCache] removeAllObjects];
}

+ (SCCacheStatistics *)colorCacheStatistics {
    return [[self colorCache] statisticsSnapshot];
}

+ (void)applyAmbientGradientToLayer:(CAGradientLayer *)layer
                           topColor:(UIColor *)topColor
                        bottomColor:(UIColor *)bottomColor
                           animated:(BOOL)animated {
    NSArray *colors = @[ (id)topColor.CGColor, (id)bottomColor.CGColor ];
    NSArray<NSNumber *> *locations = @[ @0.0, @0.58 ];
    [self updateLayer:layer colors:colors locations:locations animated:animated];
}

+ (void)applyThreeStopAmbientGradientToLayer:(CAGradientLayer *)layer
                                    topColor:(UIColor *)topColor
                                 bottomColor:(UIColor *)bottomColor
                                    animated:(BOOL)animated {
    UIColor *midColor = [self blendColor:topColor withColor:bottomColor fraction:0.62];
    NSArray *colors = @[ (id)topColor.CGColor, (id)midColor.CGColor, (id)bottomColor.CGColor ];
    NSArray<NSNumber *> *locations = @[ @0.0, @0.46, @1.0 ];
    [self updateLayer:layer colors:colors locations:locations animated:animated];
}

#pragma mark - Private Methods

+ (SCMemoryCache<NSString *, UIColor *> *)colorCache {
    static SCMemoryCache<NSString *, UIColor *> *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        SCMemoryCacheConfiguration *config = [SCMemoryCacheConfiguration defaultConfiguration];
        config.name = @"com.spotify.cache.ambient-color";
        config.countLimit = 120;
        config.shouldRemoveAllObjectsOnMemoryWarning = YES;
        cache = [[SCMemoryCache alloc] initWithConfiguration:config];
    });
    return cache;
}

+ (UIColor *)sampleAmbientColorFromCGImage:(CGImageRef)cgImage {
    const size_t dimension = 24;
    const size_t bytesPerRow = dimension * 4;
    uint8_t buffer[dimension * dimension * 4];
    memset(buffer, 0, sizeof(buffer));

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(buffer,
                                                 dimension,
                                                 dimension,
                                                 8,
                                                 bytesPerRow,
                                                 colorSpace,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(colorSpace);
    if (!context) {
        return [self defaultAmbientColor];
    }
    CGContextSetInterpolationQuality(context, kCGInterpolationLow);
    CGContextDrawImage(context, (CGRect){CGPointZero, CGSizeMake(dimension, dimension)}, cgImage);
    CGContextRelease(context);

    double redSum = 0.0;
    double greenSum = 0.0;
    double blueSum = 0.0;
    double weightSum = 0.0;
    for (size_t i = 0; i < dimension * dimension; i++) {
        size_t offset = i * 4;
        double alpha = buffer[offset + 3] / 255.0;
        if (alpha < 0.2) {
            continue;
        }
        double r = buffer[offset] / 255.0;
        double g = buffer[offset + 1] / 255.0;
        double b = buffer[offset + 2] / 255.0;
        double maxChannel = MAX(r, MAX(g, b));
        double minChannel = MIN(r, MIN(g, b));
        double saturation = maxChannel > 0.001 ? (maxChannel - minChannel) / maxChannel : 0.0;
        // Prefer richer midtones over pure black/white borders.
        double weight = 0.35 + saturation * 1.4;
        redSum += r * weight;
        greenSum += g * weight;
        blueSum += b * weight;
        weightSum += weight;
    }
    if (weightSum < 0.001) {
        return [self defaultAmbientColor];
    }
    UIColor *raw = [UIColor colorWithRed:redSum / weightSum
                                   green:greenSum / weightSum
                                    blue:blueSum / weightSum
                                   alpha:1.0];
    CGFloat hue = 0;
    CGFloat sat = 0;
    CGFloat bri = 0;
    CGFloat alpha = 1;
    if (![raw getHue:&hue saturation:&sat brightness:&bri alpha:&alpha]) {
        return [self defaultAmbientColor];
    }
    // Clamp saturation & brightness for legible white typography and atmospheric dark tone.
    CGFloat refinedSat = MIN(0.58, MAX(0.18, sat * 0.92));
    CGFloat refinedBri = MIN(0.40, MAX(0.20, bri * 0.68));
    return [UIColor colorWithHue:hue saturation:refinedSat brightness:refinedBri alpha:1.0];
}

+ (UIColor *)blendColor:(UIColor *)first withColor:(UIColor *)second fraction:(CGFloat)fraction {
    CGFloat r1 = 0, g1 = 0, b1 = 0, a1 = 1;
    CGFloat r2 = 0, g2 = 0, b2 = 0, a2 = 1;
    [first getRed:&r1 green:&g1 blue:&b1 alpha:&a1];
    [second getRed:&r2 green:&g2 blue:&b2 alpha:&a2];
    return [UIColor colorWithRed:r1 + (r2 - r1) * fraction
                           green:g1 + (g2 - g1) * fraction
                            blue:b1 + (b2 - b1) * fraction
                           alpha:1.0];
}

+ (void)updateLayer:(CAGradientLayer *)layer
             colors:(NSArray *)colors
          locations:(NSArray<NSNumber *> *)locations
           animated:(BOOL)animated {
    if (animated && ![SCAnimation reduceMotionEnabled]) {
        CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"colors"];
        animation.fromValue =
            layer.presentationLayer ? ((CAGradientLayer *)layer.presentationLayer).colors : layer.colors;
        animation.toValue = colors;
        animation.duration = SCAnimationDurationSmooth;
        animation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [layer addAnimation:animation forKey:@"sc.ambientColors"];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.colors = colors;
    layer.locations = locations;
    [CATransaction commit];
}

@end
