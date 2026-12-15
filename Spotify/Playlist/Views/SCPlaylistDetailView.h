#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SCPlaylistDetailView : UIView

@property (nonatomic, strong, readonly) UICollectionView *collectionView;
@property (nonatomic, strong, readonly) UIButton *backButton;
@property (nonatomic, strong, readonly) UIButton *statusButton;
@property (nonatomic, assign, readonly) CGFloat headerTopInset;

- (void)showStatus:(nullable NSString *)title actionable:(BOOL)actionable;
- (void)showStatus:(nullable NSString *)title loading:(BOOL)loading actionable:(BOOL)actionable;
- (void)setPlaylistTitle:(NSString *)title;
- (void)updateAmbientColorFromImage:(nullable UIImage *)image cacheKey:(nullable NSString *)cacheKey;
- (void)updateNavigationAppearance;

@end

NS_ASSUME_NONNULL_END
