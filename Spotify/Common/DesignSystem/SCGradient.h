#import <UIKit/UIKit.h>

@class SCCacheStatistics;

NS_ASSUME_NONNULL_BEGIN

typedef void (^SCAmbientColorCompletion)(UIColor *color);

@interface SCGradient : NSObject

+ (UIColor *)defaultAmbientColor;

+ (void)extractAmbientColorFromImage:(nullable UIImage *)image
                            cacheKey:(nullable NSString *)cacheKey
                          completion:(SCAmbientColorCompletion)completion;

+ (void)clearColorCache;

+ (SCCacheStatistics *)colorCacheStatistics;

+ (void)applyAmbientGradientToLayer:(CAGradientLayer *)layer
                           topColor:(UIColor *)topColor
                        bottomColor:(UIColor *)bottomColor
                           animated:(BOOL)animated;

+ (void)applyThreeStopAmbientGradientToLayer:(CAGradientLayer *)layer
                                    topColor:(UIColor *)topColor
                                 bottomColor:(UIColor *)bottomColor
                                    animated:(BOOL)animated;

@end

NS_ASSUME_NONNULL_END
