#import <UIKit/UIKit.h>
#import "SCPlaybackSnapshot.h"

@interface SCPlaybackQueueCell : UITableViewCell
@property (nonatomic, copy) void (^moreAction)(SCPlaybackTrack *track);
- (void)renderPlaybackState:(SCPlaybackSnapshot *)state;
- (void)configureWithTrack:(SCPlaybackTrack *)track current:(BOOL)current;
@end
