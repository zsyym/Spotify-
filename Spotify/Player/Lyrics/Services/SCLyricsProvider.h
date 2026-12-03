#import "SCLyricsModel.h"
#import "SCPlaybackSnapshot.h"
@interface SCLyricsProvider : NSObject
+ (void)loadTrack:(SCPlaybackTrack *)track completion:(void (^)(SCLyricsModel *model))completion;
@end
