#import <UIKit/UIKit.h>
#import "SCMusicItem.h"

NS_ASSUME_NONNULL_BEGIN

static const CGFloat SCHomeThreeRowHeight = 64.0;

@interface SCHomeThreeRowColumnCell : UICollectionViewCell

@property (nonatomic, copy, nullable) void (^selectRowAction)(NSInteger rowIndex, id<SCMusicItem> item);
@property (nonatomic, copy, nullable) void (^libraryAction)(NSInteger rowIndex, id<SCMusicItem> item);
@property (nonatomic, copy, nullable) void (^queueAction)(NSInteger rowIndex, id<SCMusicItem> item);
@property (nonatomic, copy, nullable) void (^moreAction)(NSInteger rowIndex, id<SCMusicItem> item);

- (void)configureWithItems:(NSArray<id<SCMusicItem>> *)items
                artistMode:(BOOL)artistMode
            currentTrackID:(nullable NSString *)trackID
                   playing:(BOOL)playing;
- (void)refreshVisibleRowsWithCurrentTrackID:(nullable NSString *)trackID playing:(BOOL)playing;

@end

NS_ASSUME_NONNULL_END
