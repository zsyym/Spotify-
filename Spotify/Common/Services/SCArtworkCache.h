#import <SDWebImage/SDWebImageManager.h>

NS_ASSUME_NONNULL_BEGIN

@interface SCArtworkCache : NSObject
+ (SDWebImageManager *)manager;
+ (void)measureDisk:(void (^)(NSUInteger files, NSUInteger bytes))completion;
+ (void)clearWithCompletion:(void (^)(void))completion;
#if DEBUG
+ (void)recordRequest;
+ (void)recordResult:(SDImageCacheType)type error:(nullable NSError *)error elapsed:(NSTimeInterval)elapsed;
#endif
@end

NS_ASSUME_NONNULL_END
