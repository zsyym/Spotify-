//
//  SCCacheStatistics.m
//  Spotify
//
//  Created by MacBook Air on 2026/12/9.
//

#import "SCCacheStatistics.h"

NS_ASSUME_NONNULL_BEGIN

@implementation SCCacheStatistics

#pragma mark - Lifecycle

- (instancetype)initWithHitCount:(NSUInteger)hitCount
                       missCount:(NSUInteger)missCount
                   evictionCount:(NSUInteger)evictionCount
                    expiredCount:(NSUInteger)expiredCount
              manualRemovalCount:(NSUInteger)manualRemovalCount
       memoryWarningRemovalCount:(NSUInteger)memoryWarningRemovalCount
                      totalCount:(NSUInteger)totalCount
                       totalCost:(NSUInteger)totalCost {
    self = [super init];
    if (self) {
        _hitCount = hitCount;
        _missCount = missCount;
        _evictionCount = evictionCount;
        _expiredCount = expiredCount;
        _manualRemovalCount = manualRemovalCount;
        _memoryWarningRemovalCount = memoryWarningRemovalCount;
        _totalCount = totalCount;
        _totalCost = totalCost;
    }
    return self;
}

#pragma mark - Public Methods

- (id)copyWithZone:(nullable NSZone *)zone {
    // 所有属性均不可变，直接返回自身满足值语义拷贝。
    return self;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<%@: %p hit=%lu miss=%lu rate=%.2f%% evict=%lu expired=%lu "
                                      @"manual=%lu memWarn=%lu count=%lu cost=%lu>",
                                      NSStringFromClass(self.class),
                                      self,
                                      (unsigned long)self.hitCount,
                                      (unsigned long)self.missCount,
                                      self.hitRate * 100.0,
                                      (unsigned long)self.evictionCount,
                                      (unsigned long)self.expiredCount,
                                      (unsigned long)self.manualRemovalCount,
                                      (unsigned long)self.memoryWarningRemovalCount,
                                      (unsigned long)self.totalCount,
                                      (unsigned long)self.totalCost];
}

#pragma mark - Getters

- (double)hitRate {
    double total = (double)self.hitCount + (double)self.missCount;
    if (total <= 0.0) {
        return 0.0;
    }
    return (double)self.hitCount / total;
}

@end

NS_ASSUME_NONNULL_END
