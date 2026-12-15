#import "SCAlbumDetailModel.h"
#import "SCMusicStyle.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCAlbumHeaderView : UICollectionViewCell

@property (nonatomic, strong, readonly) UIButton *artistButton;
@property (nonatomic, copy, nullable) void (^artworkLoaded)(UIImage *image, NSString *cacheKey);

- (void)showAlbum:(SCAlbumDetailModel *)model;
- (void)updateTopInset:(CGFloat)topInset;

@end

NS_ASSUME_NONNULL_END
