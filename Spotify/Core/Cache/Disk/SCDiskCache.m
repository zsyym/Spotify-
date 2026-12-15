#import "SCDiskCache.h"
#import "SCDiskFileStore.h"
#import "SCDiskSQLiteIndex.h"

@interface SCDiskCache ()
@property (nonatomic, copy) SCDiskCacheConfiguration *configuration;
@property (nonatomic, strong) SCDiskSQLiteIndex *index;
@property (nonatomic, strong) SCDiskFileStore *files;
@property (nonatomic, strong) dispatch_queue_t ioQueue;
@property (nonatomic, strong) dispatch_source_t timer;
@end

@implementation SCDiskCache

#pragma mark - Lifecycle

- (instancetype)initWithConfiguration:(SCDiskCacheConfiguration *)configuration {
    if ((self = [super init])) {
        _configuration = [configuration copy];
        _defaultTTL = configuration.defaultTTL;
        _files = [[SCDiskFileStore alloc] initWithDirectoryURL:configuration.directoryURL];
        _ioQueue = dispatch_queue_create("com.spotify.cache.disk", DISPATCH_QUEUE_SERIAL);
        NSTimeInterval interval = configuration.autoTrimInterval;
        if (interval > 0 && isfinite(interval)) {
            _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _ioQueue);
            int64_t period = MAX(0.01, MIN(interval, 86400 * 365.0)) * NSEC_PER_SEC;
            dispatch_source_set_timer(_timer, dispatch_time(DISPATCH_TIME_NOW, period), period, period / 10);
            __weak typeof(self) weakSelf = self;
            dispatch_source_set_event_handler(_timer, ^{
                [weakSelf trimOnQueue];
            });
            dispatch_resume(_timer);
        }
    }
    return self;
}

- (void)dealloc {
    if (_timer)
        dispatch_source_cancel(_timer);
    // 最后一个持有者可能是主线程，把连接的最终释放转移到 I/O 队列。
    SCDiskSQLiteIndex *index = _index;
    if (index) {
        _index = nil;
        dispatch_async(_ioQueue, ^{
            (void)index;
        });
    }
}

#pragma mark - Public Methods

- (NSData *)dataForKey:(NSString *)key {
    __block NSData *result;
    dispatch_sync(self.ioQueue, ^{
        result = [self readKey:key metadata:NULL];
    });
    return result;
}

- (BOOL)setData:(NSData *)data forKey:(NSString *)key extendedData:(NSData *)extendedData {
    __block BOOL saved;
    NSTimeInterval expiry = self.defaultTTL > 0 ? NSDate.date.timeIntervalSince1970 + self.defaultTTL : 0;
    dispatch_sync(self.ioQueue, ^{
        saved = [self writeData:data key:key expiration:expiry extendedData:extendedData];
    });
    return saved;
}

- (BOOL)removeDataForKey:(NSString *)key {
    __block BOOL removed;
    dispatch_sync(self.ioQueue, ^{
        removed = [self removeKeyOnQueue:key];
    });
    return removed;
}

- (BOOL)removeAllData {
    __block BOOL removed;
    dispatch_sync(self.ioQueue, ^{
        removed = [self clearOnQueue];
    });
    return removed;
}

- (void)trim {
    dispatch_sync(self.ioQueue, ^{
        [self trimOnQueue];
    });
}

- (void)dataForKey:(NSString *)key completion:(SCDiskCacheRead)completion {
    NSString *snapshot = [key copy];
    dispatch_async(self.ioQueue, ^{
        SCDiskStorageMetadata *metadata = nil;
        NSData *data = [self readKey:snapshot metadata:&metadata];
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(data, metadata);
        });
    });
}

- (void)setData:(NSData *)data
            forKey:(NSString *)key
    expirationTime:(NSTimeInterval)expirationTime
        completion:(SCDiskCacheCompletion)completion {
    NSData *snapshot = [data copy];
    NSString *name = [key copy];
    [self
           enqueue:^BOOL {
               return [self writeData:snapshot key:name expiration:expirationTime extendedData:nil];
           }
        completion:completion];
}

- (void)removeDataForKey:(NSString *)key completion:(SCDiskCacheCompletion)completion {
    NSString *snapshot = [key copy];
    [self
           enqueue:^BOOL {
               return [self removeKeyOnQueue:snapshot];
           }
        completion:completion];
}

- (void)removeAllWithCompletion:(SCDiskCacheCompletion)completion {
    [self
           enqueue:^BOOL {
               return [self clearOnQueue];
           }
        completion:completion];
}

- (void)measureWithCompletion:(void (^)(NSUInteger, NSUInteger))completion {
    dispatch_async(self.ioQueue, ^{
        [self trimOnQueue];
        NSUInteger count = self.index.totalCount;
        NSUInteger size = self.index.totalSize;
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(count, size);
        });
    });
}

#pragma mark - Private Methods

- (void)enqueue:(BOOL (^)(void))operation completion:(SCDiskCacheCompletion)completion {
    dispatch_async(self.ioQueue, ^{
        BOOL success = operation();
        if (completion)
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(success);
            });
    });
}

- (BOOL)prepare {
    if (self.index)
        return YES;
    if (![self.files prepareDirectories])
        return NO;
    NSURL *root = self.configuration.directoryURL;
    if (self.configuration.shouldExcludeFromBackup)
        [root setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
    self.index = [[SCDiskSQLiteIndex alloc] initWithURL:[root URLByAppendingPathComponent:@"manifest.sqlite"]];
    NSArray *entries = [self.index allMetadata];
    NSMutableSet *orphans = [self.files.filenames mutableCopy];
    if (!entries || !orphans) {
        self.index = nil;
        return NO;
    }
    [self.files emptyStagingDirectories];
    for (SCDiskStorageMetadata *entry in entries) {
        if (entry.isInline)
            continue;
        if ([orphans containsObject:entry.filename])
            [orphans removeObject:entry.filename];
        else
            [self.index removeKey:entry.key];
    }
    for (NSString *filename in orphans)
        [self.files discardFilename:filename];
    [self enforceLimits];
    return YES;
}

- (NSData *)readKey:(NSString *)key metadata:(SCDiskStorageMetadata **)metadata {
    if (!key.length || ![self prepare])
        return nil;
    SCDiskStorageMetadata *entry = [self.index metadataForKey:key];
    if (!entry)
        return nil;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSData *data = nil;
    if (![entry isExpiredAtTime:now])
        data = entry.isInline ? [self.index inlineDataForKey:key] : [self.files dataForFilename:entry.filename];
    if (!data || data.length != entry.size) {
        [self discardEntry:entry];
        return nil;
    }
    [self.index touchKey:key atTime:now];
    if (metadata)
        *metadata = entry;
    return data;
}

- (BOOL)writeData:(NSData *)data key:(NSString *)key expiration:(NSTimeInterval)expiry extendedData:(NSData *)extra {
    SCDiskCacheConfiguration *config = self.configuration;
    if (!data || !key.length || !isfinite(expiry) || (config.sizeLimit && data.length > config.sizeLimit) ||
        ![self prepare])
        return NO;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if (expiry > 0 && expiry <= now)
        return NO;
    if (config.freeDiskSpaceLimit) {
        unsigned long long free = self.files.availableBytes;
        if (free < config.freeDiskSpaceLimit || free - config.freeDiskSpaceLimit < data.length)
            return NO;
    }
    SCDiskStorageMetadata *old = [self.index metadataForKey:key];
    NSString *filename = nil;
    if (config.inlineThreshold == 0 || data.length > config.inlineThreshold) {
        // 每次写入生成独立版本。SQLite 提交前，旧索引和旧文件始终配对。
        filename = [SCDiskStorageMetadata SHA256FilenameForKey:[key stringByAppendingString:NSUUID.UUID.UUIDString]];
        if (![self.files writeData:data filename:filename])
            return NO;
    }
    SCDiskStorageMetadata *entry = [[SCDiskStorageMetadata alloc] initWithKey:key
                                                                     filename:filename
                                                                         size:data.length
                                                                  createdTime:now
                                                               lastAccessTime:now
                                                               expirationTime:expiry
                                                                 extendedData:extra];
    if (![self.index saveMetadata:entry inlineData:filename ? nil : data]) {
        [self.files discardFilename:filename];
        return NO;
    }
    [self.files discardFilename:old.filename];
    [self enforceLimits];
    return YES;
}

- (BOOL)discardEntry:(SCDiskStorageMetadata *)entry {
    if (![self.index removeKey:entry.key])
        return NO;
    [self.files discardFilename:entry.filename];
    return YES;
}

- (BOOL)removeKeyOnQueue:(NSString *)key {
    if (!key.length || ![self prepare])
        return NO;
    SCDiskStorageMetadata *entry = [self.index metadataForKey:key];
    return entry ? [self discardEntry:entry] : [self.index removeKey:key];
}

- (BOOL)clearOnQueue {
    if (![self prepare] || ![self.index removeAll])
        return NO;
    for (NSString *filename in self.files.filenames)
        [self.files discardFilename:filename];
    return YES;
}

- (void)trimOnQueue {
    if ([self prepare])
        [self enforceLimits];
}

- (void)enforceLimits {
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSArray *expired;
    while ((expired = [self.index expiredEntriesAtTime:now]).count) {
        for (SCDiskStorageMetadata *entry in expired)
            if (![self discardEntry:entry])
                return;
    }
    NSUInteger count = self.index.totalCount;
    NSUInteger size = self.index.totalSize;
    NSUInteger countLimit = self.configuration.countLimit;
    NSUInteger sizeLimit = self.configuration.sizeLimit;
    while ((countLimit && count > countLimit) || (sizeLimit && size > sizeLimit)) {
        NSArray *batch = [self.index oldestEntries];
        if (!batch.count)
            break;
        for (SCDiskStorageMetadata *entry in batch) {
            if (![self discardEntry:entry])
                return;
            count--;
            size -= MIN(size, entry.size);
            if ((!countLimit || count <= countLimit) && (!sizeLimit || size <= sizeLimit))
                return;
        }
    }
}

@end
