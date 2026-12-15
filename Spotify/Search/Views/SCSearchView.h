#import "SCMusicBrowserView.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCSearchView : SCMusicBrowserView

@property (nonatomic, strong, readonly) UIButton *historyButton;
@property (nonatomic, strong, readonly) UIButton *trendingButton, *suggestionsButton;
@property (nonatomic, strong, readonly) UIButton *statusButton;

- (void)setStatusTitle:(nullable NSString *)title loading:(BOOL)loading enabled:(BOOL)enabled;

@end

NS_ASSUME_NONNULL_END
