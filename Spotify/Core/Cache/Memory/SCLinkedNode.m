//
//  SCLinkedNode.m
//  Spotify
//
//  Created by MacBook Air on 2026/12/8.
//

#import "SCLinkedNode.h"

NS_ASSUME_NONNULL_BEGIN

NSTimeInterval const SCLinkedNodeNoExpiration = 0.0;

@implementation SCLinkedNode

#pragma mark - Lifecycle

+ (instancetype)sentinelNode {
    return [[self alloc] initWithKey:nil value:nil cost:0 expirationTime:SCLinkedNodeNoExpiration];
}

- (instancetype)initWithKey:(id<NSCopying>)key value:(id)value {
    return [self initWithKey:key value:value cost:0 expirationTime:SCLinkedNodeNoExpiration];
}

- (instancetype)initWithKey:(nullable id<NSCopying>)key
                      value:(nullable id)value
                       cost:(NSUInteger)cost
             expirationTime:(NSTimeInterval)expirationTime {
    self = [super init];
    if (self) {
        // 防御性拷贝 key：避免外部传入 NSMutableString 等可变键后修改内容，破坏哈希一致性。
        _key = [key copyWithZone:nil];
        _value = value;
        _cost = cost;
        _expirationTime = (isfinite(expirationTime) && expirationTime > SCLinkedNodeNoExpiration)
                              ? expirationTime
                              : SCLinkedNodeNoExpiration;
    }
    return self;
}

#pragma mark - Public Methods

- (BOOL)isExpiredAtTime:(NSTimeInterval)currentTime {
    if (!isfinite(self.expirationTime) || self.expirationTime <= SCLinkedNodeNoExpiration) {
        return NO;
    }
    if (!isfinite(currentTime)) {
        return NO;
    }
    return currentTime >= self.expirationTime;
}

- (NSString *)description {
    if (self.isSentinel) {
        return [NSString stringWithFormat:@"<%@: %p sentinel prev=%p next=%p>",
                                          NSStringFromClass(self.class),
                                          self,
                                          self.prev,
                                          self.next];
    }
    return [NSString stringWithFormat:@"<%@: %p key=%@ cost=%lu exp=%.3f prev=%p next=%p>",
                                      NSStringFromClass(self.class),
                                      self,
                                      self.key,
                                      (unsigned long)self.cost,
                                      self.expirationTime,
                                      self.prev,
                                      self.next];
}

#pragma mark - Getters

- (BOOL)isSentinel {
    return self.key == nil;
}

@end

NS_ASSUME_NONNULL_END
