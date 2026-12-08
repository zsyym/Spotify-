#import <UIKit/UIKit.h>
#import "SCPlaybackSnapshot.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCMiniPlayerView : UIView

@property (nonatomic, strong, readonly) UIButton *playButton;
@property (nonatomic, strong, readonly) UIButton *nextButton;
@property (nonatomic, strong, readonly) UIButton *openButton;

@property (nonatomic, strong, readonly) UIView *transitionArtworkView;
- (void)render:(SCPlaybackSnapshot *)state;
- (void)updateProgress:(SCPlaybackSnapshot *)state;

@end

NS_ASSUME_NONNULL_END
