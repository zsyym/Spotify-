#import <UIKit/UIKit.h>
#import "SCLyricsModel.h"
NS_ASSUME_NONNULL_BEGIN
@interface SCKaraokeLyricLabel : UILabel
@property (nonatomic, strong) UIColor *inactiveColor;
@property (nonatomic, strong) UIColor *activeColor;
@property (nonatomic, assign, readonly) CGFloat karaokeProgress;
- (void)setLyricText:(nullable NSString *)text
                font:(UIFont *)font
       inactiveColor:(UIColor *)inactiveColor
         activeColor:(UIColor *)activeColor
            progress:(CGFloat)progress;
// 仅真实 YRC 词时间用于渐进高亮；无逐字时间时整行高亮。
- (void)setTimedLine:(nullable SCLyricLine *)line;
- (void)updateTimeMs:(int64_t)time;
- (void)updateKaraokeProgress:(CGFloat)progress;
@end
NS_ASSUME_NONNULL_END
