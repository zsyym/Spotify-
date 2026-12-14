//
//  SCMemoryCacheConfiguration.m
//  Spotify
//
//  Created by MacBook Air on 2026/12/9.
//

#import "SCMemoryCacheConfiguration.h"

NS_ASSUME_NONNULL_BEGIN

@implementation SCMemoryCacheConfiguration

#pragma mark - Lifecycle

+ (instancetype)defaultConfiguration {
    return [[self alloc] init];
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _name = nil;
        _countLimit = 0;
        _costLimit = 0;
        _defaultTTL = 0.0;
        _autoTrimInterval = 0.0;
        _shouldRemoveAllObjectsOnMemoryWarning = YES;
        _shouldRemoveAllObjectsWhenEnteringBackground = NO;
        _shouldReleaseObjectsAsynchronously = YES;
    }
    return self;
}

#pragma mark - Public Methods

- (id)copyWithZone:(nullable NSZone *)zone {
    SCMemoryCacheConfiguration *copy = [[[self class] allocWithZone:zone] init];
    copy.name = self.name;
    copy.countLimit = self.countLimit;
    copy.costLimit = self.costLimit;
    copy.defaultTTL = self.defaultTTL;
    copy.autoTrimInterval = self.autoTrimInterval;
    copy.shouldRemoveAllObjectsOnMemoryWarning = self.shouldRemoveAllObjectsOnMemoryWarning;
    copy.shouldRemoveAllObjectsWhenEnteringBackground = self.shouldRemoveAllObjectsWhenEnteringBackground;
    copy.shouldReleaseObjectsAsynchronously = self.shouldReleaseObjectsAsynchronously;
    return copy;
}

@end

NS_ASSUME_NONNULL_END
