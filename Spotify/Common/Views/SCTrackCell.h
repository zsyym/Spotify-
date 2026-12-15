#import <UIKit/UIKit.h>
#import "SCTrack.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCTrackCell : UICollectionViewCell

@property (nonatomic, copy, nullable) void (^libraryAction)(SCTrack *track);
@property (nonatomic, copy, nullable) void (^queueAction)(SCTrack *track);
@property (nonatomic, copy, nullable) void (^moreAction)(SCTrack *track);

- (void)configureWithTrack:(SCTrack *)track;
- (void)configureWithTrack:(SCTrack *)track current:(BOOL)current playing:(BOOL)playing;
- (void)configureWithTrack:(SCTrack *)track current:(BOOL)current playing:(BOOL)playing saved:(BOOL)saved;

@end

NS_ASSUME_NONNULL_END
