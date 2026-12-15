#import <UIKit/UIKit.h>
#import "SCTrack.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCPlaylistTrackCell : UICollectionViewCell

@property (nonatomic, copy, nullable) void (^moreAction)(SCTrack *track);

- (void)configureWithTrack:(SCTrack *)track;
- (void)configureWithTrack:(SCTrack *)track current:(BOOL)current playing:(BOOL)playing;

@end

NS_ASSUME_NONNULL_END
