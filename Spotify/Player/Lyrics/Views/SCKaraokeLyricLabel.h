#import <UIKit/UIKit.h>
#import "SCLyricsModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCKaraokeLyricLabel : UILabel

@property (nonatomic, strong) UIColor *inactiveColor;
@property (nonatomic, strong) UIColor *activeColor;
@property (nonatomic, assign, readonly) CGFloat karaokeProgress;

/// Computes the effective singing duration for a timed line (cache per active line to avoid per-frame scanning).
+ (NSTimeInterval)effectiveDurationForLines:(NSArray<SCLyricLine *> *)lines
                                    atIndex:(NSInteger)index
                                   duration:(NSTimeInterval)duration;

/// Computes normalized [0, 1] progress using a precomputed effective duration.
+ (CGFloat)progressForStartTime:(NSTimeInterval)startTime
              effectiveDuration:(NSTimeInterval)effectiveDuration
                         atTime:(NSTimeInterval)currentTime;

- (void)setLyricText:(nullable NSString *)text
                font:(UIFont *)font
       inactiveColor:(UIColor *)inactiveColor
         activeColor:(UIColor *)activeColor
            progress:(CGFloat)progress;

- (void)updateKaraokeProgress:(CGFloat)progress;

@end

NS_ASSUME_NONNULL_END
