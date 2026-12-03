#import <UIKit/UIKit.h>
#import "SCMusicItem.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCPlaylistCardView : UIView

- (void)cancelArtworkLoad;
- (void)configureWithItem:(id<SCMusicItem>)item showsSubtitle:(BOOL)showsSubtitle;
- (void)configureWithItem:(id<SCMusicItem>)item showsSubtitle:(BOOL)showsSubtitle featured:(BOOL)featured;

@end

NS_ASSUME_NONNULL_END
