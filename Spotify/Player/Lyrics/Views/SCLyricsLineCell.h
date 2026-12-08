#import <UIKit/UIKit.h>
#import "SCLyricsModel.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SCLyricLineState) {
    SCLyricLineStatePast,
    SCLyricLineStateCurrent,
    SCLyricLineStateUpcoming,
    SCLyricLineStatePlain
};

@interface SCLyricsLineCell : UITableViewCell

- (void)configureWithLine:(SCLyricLine *)line
          showTranslation:(BOOL)showTranslation
                    state:(SCLyricLineState)state
                 progress:(CGFloat)progress
                 animated:(BOOL)animated;

- (void)updateTimeMs:(int64_t)time;

- (void)updateKaraokeProgress:(CGFloat)progress;

@end

NS_ASSUME_NONNULL_END
