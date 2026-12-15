#import <AVFoundation/AVFoundation.h>
#import "SCAudioCache.h"

NS_ASSUME_NONNULL_BEGIN
/// 引擎在当前 AVPlayerItem 生命周期内强持有此代理。
@interface SCAudioResourceLoader : NSObject <AVAssetResourceLoaderDelegate>
@property (nonatomic, strong, readonly) AVURLAsset *asset;
@property (atomic, strong, readonly, nullable) NSError *loadingError;
@property (atomic, assign, readonly) NSUInteger networkBytes;
@property (atomic, assign, readonly) NSUInteger cacheBytes;
- (instancetype)initWithURL:(NSURL *)url
                   identity:(NSString *)identity
                      store:(SCAudioSegmentStore *)store
              configuration:(NSURLSessionConfiguration *)configuration;
- (instancetype)init NS_UNAVAILABLE;
- (void)invalidate;
@end
NS_ASSUME_NONNULL_END
