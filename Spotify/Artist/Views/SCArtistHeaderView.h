#import "SCArtist.h"
#import "SCMusicStyle.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCArtistHeaderView : UICollectionViewCell

@property (nonatomic, copy, nullable) void (^artworkLoaded)(UIImage *image, NSString *cacheKey);

- (void)showArtist:(SCArtist *)artist;

@end

NS_ASSUME_NONNULL_END
