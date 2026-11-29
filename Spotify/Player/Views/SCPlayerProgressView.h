#import <UIKit/UIKit.h>
#import "SCPlaybackResource.h"
#import "SCPlaybackSnapshot.h"
#import "SCScrubberView.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCPlayerProgressView : UIView

@property (nonatomic, strong, readonly) SCScrubberView *slider;
@property (nonatomic, strong, readonly) UIButton *qualityButton;

- (void)render:(SCPlaybackSnapshot *)state;
- (void)renderAudioResource:(nullable SCPlaybackResource *)resource;

@end

NS_ASSUME_NONNULL_END
