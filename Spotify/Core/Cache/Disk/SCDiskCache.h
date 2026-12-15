#import "SCDiskCacheConfiguration.h"
#import "SCDiskStorageMetadata.h"

NS_ASSUME_NONNULL_BEGIN
typedef void (^SCDiskCacheRead)(NSData *_Nullable data, SCDiskStorageMetadata *_Nullable metadata);
typedef void (^SCDiskCacheCompletion)(BOOL success);

/// 每个专用目录只创建一个实例。同步接口供后台任务使用，异步完成回调统一回主线程。
@interface SCDiskCache : NSObject
@property (nonatomic, assign, readonly) NSTimeInterval defaultTTL;
- (instancetype)initWithConfiguration:(SCDiskCacheConfiguration *)configuration;
- (instancetype)init NS_UNAVAILABLE;
- (nullable NSData *)dataForKey:(NSString *)key;
- (BOOL)setData:(NSData *)data forKey:(NSString *)key extendedData:(nullable NSData *)extendedData;
- (BOOL)removeDataForKey:(NSString *)key;
- (BOOL)removeAllData;
- (void)trim;
- (void)dataForKey:(NSString *)key completion:(SCDiskCacheRead)completion;
- (void)setData:(NSData *)data
            forKey:(NSString *)key
    expirationTime:(NSTimeInterval)expirationTime
        completion:(nullable SCDiskCacheCompletion)completion;
- (void)removeDataForKey:(NSString *)key completion:(nullable SCDiskCacheCompletion)completion;
- (void)removeAllWithCompletion:(nullable SCDiskCacheCompletion)completion;
- (void)measureWithCompletion:(void (^)(NSUInteger count, NSUInteger bytes))completion;
@end
NS_ASSUME_NONNULL_END
