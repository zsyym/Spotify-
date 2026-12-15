#import "SCDiskStorageMetadata.h"

NS_ASSUME_NONNULL_BEGIN
/// 单队列独占连接。查询失败返回 nil，空结果返回空数组。
@interface SCDiskSQLiteIndex : NSObject
- (nullable instancetype)initWithURL:(NSURL *)url;
- (nullable NSArray<SCDiskStorageMetadata *> *)allMetadata;
- (nullable NSArray<SCDiskStorageMetadata *> *)oldestEntries;
- (nullable NSArray<SCDiskStorageMetadata *> *)expiredEntriesAtTime:(NSTimeInterval)now;
- (nullable SCDiskStorageMetadata *)metadataForKey:(NSString *)key;
- (nullable NSData *)inlineDataForKey:(NSString *)key;
- (BOOL)saveMetadata:(SCDiskStorageMetadata *)metadata inlineData:(nullable NSData *)data;
- (BOOL)removeKey:(NSString *)key;
- (BOOL)removeAll;
- (void)touchKey:(NSString *)key atTime:(NSTimeInterval)now;
- (NSUInteger)totalSize;
- (NSUInteger)totalCount;
@end
NS_ASSUME_NONNULL_END
