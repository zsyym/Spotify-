#import <UIKit/UIKit.h>
#import "SCLyricsModel.h"
#import "SCPlaybackResource.h"
#import "SCPlaybackSnapshot.h"
#import "SCPlayerControlsView.h"
#import "SCPlayerProgressView.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCPlayerView : UIView

@property (nonatomic, strong, readonly) UIButton *closeButton;
@property (nonatomic, strong, readonly) UIButton *favoriteButton;
@property (nonatomic, strong, readonly) UIButton *deviceButton;
@property (nonatomic, strong, readonly) UIButton *shareButton;
@property (nonatomic, strong, readonly) UIButton *moreButton;
@property (nonatomic, strong, readonly) UIButton *queueButton;
@property (nonatomic, strong, readonly) SCPlayerProgressView *progressView;
@property (nonatomic, strong, readonly) SCPlayerControlsView *controlsView;
@property (nonatomic, copy, nullable) void (^openLyricsAction)(void);
@property (nonatomic, copy, nullable) void (^seekLyricAction)(NSTimeInterval startTime);

@property (nonatomic, strong, readonly) UIView *transitionArtworkView;
- (void)render:(SCPlaybackSnapshot *)state;
- (void)render:(SCPlaybackSnapshot *)state changes:(SCPlaybackChanges)changes;
- (BOOL)canBeginDismissAtPoint:(CGPoint)point;
- (void)renderAudioQuality:(SCPlaybackSnapshot *)resource;
- (void)renderLyricLines:(NSArray<SCLyricLine *> *)lines
             activeIndex:(NSInteger)activeIndex
                   timed:(BOOL)timed
                progress:(CGFloat)progress
              statusText:(nullable NSString *)statusText;
- (void)updateInlineLyricTimeMs:(int64_t)time;

- (void)updateInlineLyricProgress:(CGFloat)progress;

@end

NS_ASSUME_NONNULL_END
