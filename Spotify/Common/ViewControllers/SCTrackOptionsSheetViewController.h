#import <UIKit/UIKit.h>
#import "SCTrack.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCTrackOptionsSheetViewController : UIViewController

+ (void)presentForTrack:(SCTrack *)track from:(UIViewController *)presenter;

- (instancetype)initWithTrack:(SCTrack *)track presenter:(UIViewController *)presenter;

@end

NS_ASSUME_NONNULL_END
