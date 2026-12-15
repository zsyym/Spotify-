#import <UIKit/UIKit.h>
#import "SCMusicItem.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCHomeWaterfallCell : UICollectionViewCell

+ (CGFloat)estimatedTextBlockHeightForItem:(id<SCMusicItem>)item width:(CGFloat)width;
+ (CGFloat)estimatedHeightForItem:(id<SCMusicItem>)item width:(CGFloat)width aspectRatio:(CGFloat)aspectRatio;

- (void)configureWithItem:(id<SCMusicItem>)item badge:(nullable NSString *)badge;

@end

NS_ASSUME_NONNULL_END
