#import "SCMemoryCache.h"
#import "SCDiskCache.h"

NS_ASSUME_NONNULL_BEGIN
/// 主线程协调。模型留在 L1，调用者提供可持久化的字节，解码在后台完成。
@interface SCDataCache<ObjectType> : NSObject
@property (nonatomic, strong, readonly) SCMemoryCache<NSString *, ObjectType> *memory;
@property (nonatomic, strong, readonly, nullable) SCDiskCache *disk;
- (instancetype)initWithMemory:(SCMemoryCache *)memory disk:(nullable SCDiskCache *)disk;
- (instancetype)init NS_UNAVAILABLE;
- (void)objectForKey:(NSString *)key
             decoder:(ObjectType _Nullable (^)(NSData *data, NSUInteger *cost))decoder
          completion:(void (^)(ObjectType _Nullable object))completion;
- (void)setObject:(ObjectType)object cost:(NSUInteger)cost encodedData:(nullable NSData *)data forKey:(NSString *)key;
- (void)removeObjectForKey:(NSString *)key;
- (void)clearWithCompletion:(nullable SCDiskCacheCompletion)completion;
@end
NS_ASSUME_NONNULL_END
