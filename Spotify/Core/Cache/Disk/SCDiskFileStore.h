#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
/// 仅由所属磁盘缓存的串行队列调用。
@interface SCDiskFileStore : NSObject
- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL;
- (BOOL)prepareDirectories;
- (unsigned long long)availableBytes;
- (BOOL)writeData:(NSData *)data filename:(NSString *)filename;
- (nullable NSData *)dataForFilename:(NSString *)filename;
- (void)discardFilename:(nullable NSString *)filename;
- (nullable NSSet<NSString *> *)filenames;
- (void)emptyStagingDirectories;
@end
NS_ASSUME_NONNULL_END
