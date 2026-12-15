#import "SCAudioByteRange.h"

@class SCPlaybackResource, SCDiskCache;
NS_ASSUME_NONNULL_BEGIN
@interface SCAudioCacheConfiguration : NSObject
@property (nonatomic, assign, readonly) int64_t segmentSize;
@property (nonatomic, assign, readonly) NSUInteger sizeLimit;
@property (nonatomic, assign, readonly) NSTimeInterval ttl;
@end

@interface SCAudioCacheMetadata : NSObject
@property (nonatomic, copy, readonly) NSString *identity;
@property (nonatomic, copy, readonly) NSString *contentType;
@property (nonatomic, copy, readonly) NSString *etag;
@property (nonatomic, assign, readonly) int64_t length;
- (instancetype)initWithIdentity:(NSString *)identity
                     contentType:(NSString *)contentType
                            etag:(NSString *)etag
                          length:(int64_t)length;
- (instancetype)init NS_UNAVAILABLE;
@end

/// 同步入口仅限后台加载队列，所有实例共用同一份磁盘缓存。
@interface SCAudioSegmentStore : NSObject
@property (atomic, assign, readonly) NSUInteger generation;
- (instancetype)initWithDisk:(SCDiskCache *)disk;
- (instancetype)init NS_UNAVAILABLE;
- (nullable NSData *)dataForIdentity:(NSString *)identity range:(SCAudioByteRange *)range;
- (void)storeData:(NSData *)data
         identity:(NSString *)identity
            range:(SCAudioByteRange *)range
       generation:(NSUInteger)generation;
- (void)clearWithCompletion:(dispatch_block_t)completion;
- (void)measure:(void (^)(NSUInteger count, NSUInteger bytes))completion;
@end

@interface SCAudioCache : NSObject
@property (class, nonatomic, readonly) SCAudioSegmentStore *sharedStore;
+ (nullable NSString *)identityForResource:(nullable SCPlaybackResource *)resource url:(NSURL *)url;
@end
NS_ASSUME_NONNULL_END
