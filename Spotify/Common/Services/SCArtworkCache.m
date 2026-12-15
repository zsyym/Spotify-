#import "SCArtworkCache.h"
#import <SDWebImage/SDWebImage.h>

@implementation SCArtworkCache

#pragma mark - Public Methods

+ (SDWebImageManager *)manager {
    static SDWebImageManager *manager;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SDImageCacheConfig *config = [SDImageCacheConfig new];
        config.maxMemoryCount = 200;
        config.maxMemoryCost = 64 * 1024 * 1024;
        config.maxDiskSize = 256 * 1024 * 1024;
        config.maxDiskAge = 7 * 24 * 60 * 60;
        SDImageCache *cache = [[SDImageCache alloc] initWithNamespace:@"spotify-artwork"
                                                   diskCacheDirectory:nil
                                                               config:config];
        manager = [[SDWebImageManager alloc] initWithCache:cache loader:SDWebImageDownloader.sharedDownloader];
    });
    return manager;
}

+ (void)measureDisk:(void (^)(NSUInteger, NSUInteger))completion {
    [(SDImageCache *)self.manager.imageCache calculateSizeWithCompletionBlock:^(NSUInteger files, NSUInteger bytes) {
#if DEBUG
        NSLog(@"[Artwork] diskFiles=%lu diskBytes=%lu", (unsigned long)files, (unsigned long)bytes);
#endif
        completion(files, bytes);
    }];
}

+ (void)clearWithCompletion:(void (^)(void))completion {
    SDImageCache *cache = (SDImageCache *)self.manager.imageCache;
    [cache clearMemory];
    [cache clearDiskOnCompletion:completion];
}

#if DEBUG
// All instrumentation calls originate from the main-thread view binding and completion.
static NSUInteger requestCount, memoryHits, diskHits, uncached, failures, cancelled;
static NSTimeInterval totalElapsed;

+ (void)recordRequest {
    requestCount++;
}

+ (void)recordResult:(SDImageCacheType)type error:(NSError *)error elapsed:(NSTimeInterval)elapsed {
    if ([error.domain isEqual:SDWebImageErrorDomain] && error.code == SDWebImageErrorCancelled) {
        cancelled++;
    } else if (error) {
        failures++;
    } else if (type == SDImageCacheTypeMemory) {
        memoryHits++;
    } else if (type == SDImageCacheTypeDisk) {
        diskHits++;
    } else {
        uncached++;
    }
    totalElapsed += elapsed;
    NSUInteger completed = memoryHits + diskHits + uncached + failures + cancelled;
    if (completed == 1 || completed % 25 == 0) {
        NSLog(@"[Artwork] requests=%lu memory=%lu disk=%lu uncached=%lu failed=%lu cancelled=%lu meanMs=%.1f",
              (unsigned long)requestCount,
              (unsigned long)memoryHits,
              (unsigned long)diskHits,
              (unsigned long)uncached,
              (unsigned long)failures,
              (unsigned long)cancelled,
              totalElapsed * 1000 / completed);
    }
}
#endif
@end
