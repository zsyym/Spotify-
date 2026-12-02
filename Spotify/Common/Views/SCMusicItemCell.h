#import <UIKit/UIKit.h>
#import "SCAlbum.h"
#import "SCPlaylist.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCMusicItemCell : UICollectionViewCell

@property (nonatomic, copy, nullable) void (^moreAction)(id<SCMusicItem> item);

- (void)showItem:(id<SCMusicItem>)item detail:(NSString *)detail grid:(BOOL)grid;
- (void)showItem:(id<SCMusicItem>)item
          detail:(NSString *)detail
            grid:(BOOL)grid
         current:(BOOL)current
         playing:(BOOL)playing;

@end

NS_ASSUME_NONNULL_END
