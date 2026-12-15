#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^SCArtworkLoadedBlock)(UIImage *image);

@interface SCArtworkImageView : UIImageView

/// Decode budget in points for square covers (64 by default).
@property (nonatomic, assign) CGFloat thumbnailSide;

- (void)showURL:(nullable NSURL *)url placeholderName:(nullable NSString *)name;
- (void)showURL:(nullable NSURL *)url
    placeholderName:(nullable NSString *)name
         completion:(nullable SCArtworkLoadedBlock)completion;
- (void)cancelArtworkLoad;

@end

NS_ASSUME_NONNULL_END
