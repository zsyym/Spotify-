#import "SCAudioCache.h"

NS_ASSUME_NONNULL_BEGIN
/// prefix 为当前片已验证响应头后的连续前缀，仅限回调内同步读取。
typedef void (^SCAudioRangeProgress)(NSData *prefix, NSUInteger received);
typedef void (^SCAudioRangeCompletion)(NSData *_Nullable data,
                                       SCAudioCacheMetadata *_Nullable metadata,
                                       NSError *_Nullable error);

/// 所有调用及回调在同一串行队列。销毁前须调用 invalidate。
@interface SCAudioRangeDownloader : NSObject
- (instancetype)initWithURL:(NSURL *)url
                   identity:(NSString *)identity
              configuration:(NSURLSessionConfiguration *)configuration
                      queue:(dispatch_queue_t)queue;
- (instancetype)init NS_UNAVAILABLE;
- (NSURLSessionDataTask *)download:(SCAudioByteRange *)range
                          metadata:(nullable SCAudioCacheMetadata *)metadata
                          progress:(nullable SCAudioRangeProgress)progress
                        completion:(SCAudioRangeCompletion)completion;
- (void)cancel:(NSURLSessionDataTask *)task;
- (void)invalidate;
@end
NS_ASSUME_NONNULL_END
