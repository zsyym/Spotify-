#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^SCArtworkLoadedBlock)(UIImage *image);

@interface SCArtworkImageView : UIImageView

- (void)showURL:(nullable NSURL *)url placeholderName:(nullable NSString *)name;
- (void)showURL:(nullable NSURL *)url
    placeholderName:(nullable NSString *)name
         completion:(nullable SCArtworkLoadedBlock)completion;
- (void)cancelArtworkLoad;

@end

NS_ASSUME_NONNULL_END
