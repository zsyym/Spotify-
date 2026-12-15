#import "SCDiskStorageMetadata.h"

#import <CommonCrypto/CommonDigest.h>

NS_ASSUME_NONNULL_BEGIN

NSTimeInterval const SCDiskStorageNoExpiration = 0.0;

/// 允许的轻微 NTP 校时抖动容差（秒）；若当前系统时间比创建时间倒退超过此值，保守判定限时条目已过期。
NSTimeInterval const SCDiskClockRollbackTolerance = 60.0;

@implementation SCDiskStorageMetadata

#pragma mark - Lifecycle

- (instancetype)initWithKey:(NSString *)key
                   filename:(nullable NSString *)filename
                       size:(NSUInteger)size
                createdTime:(NSTimeInterval)createdTime
             lastAccessTime:(NSTimeInterval)lastAccessTime
             expirationTime:(NSTimeInterval)expirationTime
               extendedData:(nullable NSData *)extendedData {
    self = [super init];
    if (self) {
        _key = [key copy];
        _filename = filename.length > 0 ? [filename copy] : nil;
        _size = size;
        _createdTime = isfinite(createdTime) ? createdTime : 0.0;
        _lastAccessTime = isfinite(lastAccessTime) ? lastAccessTime : _createdTime;
        _expirationTime = (isfinite(expirationTime) && expirationTime > SCDiskStorageNoExpiration)
                              ? expirationTime
                              : SCDiskStorageNoExpiration;
        _extendedData = [extendedData copy];
    }
    return self;
}

#pragma mark - Public Methods

+ (NSString *)SHA256FilenameForKey:(NSString *)key {
    NSData *utf8Data = [key dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    const void *bytes = utf8Data.length > 0 ? utf8Data.bytes : "";
    CC_SHA256(bytes, (CC_LONG)utf8Data.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (NSUInteger i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", digest[i]];
    }
    return [hex copy];
}

- (BOOL)isExpiredAtTime:(NSTimeInterval)currentEpochTime {
    if (!isfinite(self.expirationTime) || self.expirationTime <= SCDiskStorageNoExpiration) {
        return NO;
    }
    if (!isfinite(currentEpochTime)) {
        return NO;
    }
    if (currentEpochTime >= self.expirationTime) {
        return YES;
    }
    // 防御系统墙上时钟被大幅向后倒拨：避免有限 TTL 缓存因改系统时间而无限期滞留。
    if (self.createdTime > 0.0 && currentEpochTime + SCDiskClockRollbackTolerance < self.createdTime) {
        return YES;
    }
    return NO;
}

- (id)copyWithZone:(nullable NSZone *)zone {
    // 所有字段均为只读不可变副本，直接返回自身满足值语义拷贝。
    return self;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<%@: %p key=%@ mode=%@ size=%lu lastAccess=%.0f exp=%.0f>",
                                      NSStringFromClass(self.class),
                                      self,
                                      self.key,
                                      self.isInline ? @"inline" : self.filename,
                                      (unsigned long)self.size,
                                      self.lastAccessTime,
                                      self.expirationTime];
}

#pragma mark - Getters

- (BOOL)isInline {
    return self.filename.length == 0;
}

@end

NS_ASSUME_NONNULL_END
