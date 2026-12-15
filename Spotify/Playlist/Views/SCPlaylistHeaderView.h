#import <UIKit/UIKit.h>
#import "SCPlaylistDetailModel.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SCPlaylistAction) {
    SCPlaylistActionSave,
    SCPlaylistActionDownload,
    SCPlaylistActionMore,
    SCPlaylistActionShuffle,
    SCPlaylistActionPlay
};

@interface SCPlaylistHeaderView : UICollectionReusableView

@property (nonatomic, copy, nullable) void (^actionHandler)(SCPlaylistAction action);
@property (nonatomic, copy, nullable) void (^artworkLoaded)(UIImage *image, NSString *cacheKey);

- (void)configureWithModel:(SCPlaylistDetailModel *)model shuffleEnabled:(BOOL)shuffleEnabled;
- (void)configureWithModel:(SCPlaylistDetailModel *)model shuffleEnabled:(BOOL)shuffleEnabled playing:(BOOL)playing;
- (void)showSaved:(BOOL)saved shuffleEnabled:(BOOL)shuffleEnabled;
- (void)showSaved:(BOOL)saved shuffleEnabled:(BOOL)shuffleEnabled playing:(BOOL)playing;
- (void)updateTopInset:(CGFloat)topInset;
- (void)applyScrollOffset:(CGFloat)offsetY;
- (CGFloat)titleBottomInView:(UIView *)view;

@end

NS_ASSUME_NONNULL_END
