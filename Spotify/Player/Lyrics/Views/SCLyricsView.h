#import <UIKit/UIKit.h>
#import "SCLyricsModel.h"
#import "SCPlaybackSnapshot.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCLyricsView : UIView

@property (nonatomic, strong, readonly) UIButton *back;
@property (nonatomic, strong, readonly) UIButton *play;
@property (nonatomic, strong, readonly) UIButton *share;
@property (nonatomic, copy, nullable) void (^seekLine)(NSTimeInterval time);

- (void)beginTrack:(nullable SCPlaybackTrack *)track;
- (void)display:(nullable SCLyricsModel *)model;
- (void)highlight:(NSInteger)index progress:(CGFloat)progress;
- (void)renderPlayback:(SCPlaybackSnapshot *)state;

@end

NS_ASSUME_NONNULL_END
