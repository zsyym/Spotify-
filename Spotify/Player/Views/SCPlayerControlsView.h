#import <UIKit/UIKit.h>
#import "SCPlaybackSnapshot.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCPlayerControlsView : UIView

@property (nonatomic, strong, readonly) UIButton *modeButton;
@property (nonatomic, strong, readonly) UIButton *previousButton;
@property (nonatomic, strong, readonly) UIButton *playButton;
@property (nonatomic, strong, readonly) UIButton *nextButton;
@property (nonatomic, strong, readonly) UIButton *lyricsButton;

- (void)render:(SCPlaybackSnapshot *)state;

@end

NS_ASSUME_NONNULL_END
