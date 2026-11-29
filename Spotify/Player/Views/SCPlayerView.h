#import <UIKit/UIKit.h>
#import "SCPlaybackResource.h"
#import "SCPlaybackSnapshot.h"
#import "SCPlayerControlsView.h"
#import "SCPlayerProgressView.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCPlayerView : UIView

@property (nonatomic, strong, readonly) UIButton *closeButton;
@property (nonatomic, strong, readonly) UIButton *favoriteButton;
@property (nonatomic, strong, readonly) UIControl *lyricPreviewButton;
@property (nonatomic, strong, readonly) UIButton *deviceButton;
@property (nonatomic, strong, readonly) UIButton *shareButton;
@property (nonatomic, strong, readonly) UIButton *moreButton;
@property (nonatomic, strong, readonly) UIButton *queueButton;
@property (nonatomic, strong, readonly) SCPlayerProgressView *progressView;
@property (nonatomic, strong, readonly) SCPlayerControlsView *controlsView;

- (void)render:(SCPlaybackSnapshot *)state;
- (void)renderAudioResource:(nullable SCPlaybackResource *)resource;
- (void)renderLyricPreview:(nullable NSString *)text active:(BOOL)active;

@end

NS_ASSUME_NONNULL_END
