#import "SCDataCache.h"

@interface SCDataCache ()
@property (nonatomic, strong) dispatch_queue_t decodeQueue;
@property (nonatomic, strong) NSMapTable<NSString *, NSObject *> *versions;
@end

@implementation SCDataCache

#pragma mark - Lifecycle

- (instancetype)initWithMemory:(SCMemoryCache *)memory disk:(SCDiskCache *)disk {
    if ((self = [super init])) {
        _memory = memory;
        _disk = disk;
        _decodeQueue = dispatch_queue_create("com.spotify.cache.decode", DISPATCH_QUEUE_SERIAL);
        _versions = [NSMapTable strongToWeakObjectsMapTable];
    }
    return self;
}

#pragma mark - Public Methods

- (void)objectForKey:(NSString *)key
             decoder:(id (^)(NSData *, NSUInteger *))decoder
          completion:(void (^)(id))completion {
    NSAssert(NSThread.isMainThread, @"主线程协调多级缓存");
    key = [key copy];
    id hit = [self.memory objectForKey:key];
    if (hit || !self.disk) {
        completion(hit);
        return;
    }
    NSObject *version = [self versionForKey:key];
    [self.disk dataForKey:key
               completion:^(NSData *data, SCDiskStorageMetadata *metadata) {
                   if (!data || [self.versions objectForKey:key] != version) {
                       completion([self.versions objectForKey:key] == version ? nil : [self.memory objectForKey:key]);
                       return;
                   }
                   dispatch_async(self.decodeQueue, ^{
                       NSUInteger cost = data.length;
                       id object = decoder(data, &cost);
                       dispatch_async(dispatch_get_main_queue(), ^{
                           if ([self.versions objectForKey:key] != version) {
                               completion([self.memory objectForKey:key]);
                               return;
                           }
                           if (!object || [metadata isExpiredAtTime:NSDate.date.timeIntervalSince1970]) {
                               [self removeObjectForKey:key];
                               completion(nil);
                               return;
                           }
                           [self cacheObject:object key:key cost:cost expiration:metadata.expirationTime];
                           completion(object);
                       });
                   });
               }];
}

- (void)setObject:(id)object cost:(NSUInteger)cost encodedData:(NSData *)data forKey:(NSString *)key {
    NSAssert(NSThread.isMainThread, @"主线程协调多级缓存");
    key = [key copy];
    [self.versions removeObjectForKey:key];
    NSTimeInterval expiry = self.disk.defaultTTL > 0 ? NSDate.date.timeIntervalSince1970 + self.disk.defaultTTL : 0;
    [self cacheObject:object key:key cost:cost expiration:expiry];
    if (!data) {
        [self.disk removeDataForKey:key completion:nil];
        return;
    }
    NSObject *version = [self versionForKey:key];
    __weak typeof(self) weakSelf = self;
    [self.disk setData:data
                forKey:key
        expirationTime:expiry
            completion:^(BOOL success) {
                typeof(self) self = weakSelf;
                if (!success && [self.versions objectForKey:key] == version) {
                    [self.versions removeObjectForKey:key];
                    [self.disk removeDataForKey:key completion:nil];
                }
            }];
}

- (void)removeObjectForKey:(NSString *)key {
    NSAssert(NSThread.isMainThread, @"主线程协调多级缓存");
    [self.versions removeObjectForKey:key];
    [self.memory removeObjectForKey:key];
    [self.disk removeDataForKey:key completion:nil];
}

- (void)clearWithCompletion:(SCDiskCacheCompletion)completion {
    NSAssert(NSThread.isMainThread, @"主线程协调多级缓存");
    [self.versions removeAllObjects];
    [self.memory removeAllObjects];
    if (self.disk)
        [self.disk removeAllWithCompletion:completion];
    else if (completion)
        completion(YES);
}

#pragma mark - Private Methods

- (NSObject *)versionForKey:(NSString *)key {
    NSObject *version = [self.versions objectForKey:key];
    if (!version) {
        version = [NSObject new];
        [self.versions setObject:version forKey:key];
    }
    return version;
}

- (void)cacheObject:(id)object key:(NSString *)key cost:(NSUInteger)cost expiration:(NSTimeInterval)expiry {
    NSTimeInterval ttl = self.memory.defaultTTL;
    if (expiry > 0) {
        NSTimeInterval remaining = expiry - NSDate.date.timeIntervalSince1970;
        if (remaining <= 0)
            return;
        ttl = ttl > 0 ? MIN(ttl, remaining) : remaining;
    }
    [self.memory setObject:object forKey:key cost:cost ttl:ttl];
}

@end
