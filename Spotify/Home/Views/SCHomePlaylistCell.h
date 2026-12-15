#import <UIKit/UIKit.h>
#import "SCMusicItem.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCHomePlaylistCell : UICollectionViewCell

- (void)configureWithItem:(id<SCMusicItem>)item album:(BOOL)album;
- (void)configureWithItem:(id<SCMusicItem>)item album:(BOOL)album featured:(BOOL)featured;

@end

NS_ASSUME_NONNULL_END
