#import "SCMusicStyle.h"
#import "SCTrack.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCNumberedTrackCell : UICollectionViewCell

@property (nonatomic, strong, readonly) UIButton *moreButton;
@property (nonatomic, copy, nullable) void (^moreAction)(SCTrack *track);

- (void)showTrack:(SCTrack *)track
           number:(NSUInteger)number
          artwork:(BOOL)artwork
          current:(BOOL)current
          playing:(BOOL)playing;

@end

NS_ASSUME_NONNULL_END
