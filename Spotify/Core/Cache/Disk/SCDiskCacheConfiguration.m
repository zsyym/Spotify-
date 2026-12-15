#import "SCDiskCacheConfiguration.h"

NS_ASSUME_NONNULL_BEGIN

NSUInteger const SCDiskCacheDefaultInlineThreshold = 20 * 1024;
NSUInteger const SCDiskCacheDefaultSizeLimit = 64 * 1024 * 1024;
NSUInteger const SCDiskCacheDefaultFreeDiskSpaceLimit = 50 * 1024 * 1024;
NSTimeInterval const SCDiskCacheDefaultAutoTrimInterval = 60.0;

static NSString *SCSanitizedNamespaceName(NSString *name) {
    NSCharacterSet *allowed = [NSCharacterSet
        characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"];
    NSMutableString *sanitized = [NSMutableString stringWithCapacity:name.length];
    for (NSUInteger i = 0; i < name.length; i++) {
        unichar ch = [name characterAtIndex:i];
        if ([allowed characterIsMember:ch]) {
            [sanitized appendFormat:@"%C", ch];
        } else {
            [sanitized appendString:@"_"];
        }
    }
    // 防止 "."、".." 或空字符串导致目录路径穿越。
    if (sanitized.length == 0 || [sanitized isEqualToString:@"."] || [sanitized isEqualToString:@".."]) {
        return @"default";
    }
    return [sanitized copy];
}

@implementation SCDiskCacheConfiguration

#pragma mark - Lifecycle

+ (instancetype)configurationWithName:(NSString *)name {
    NSString *safeName = SCSanitizedNamespaceName(name);
    NSURL *cachesDir =
        [[NSFileManager defaultManager] URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    if (!cachesDir) {
        cachesDir = [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
    }
    NSURL *rootURL = [[cachesDir URLByAppendingPathComponent:@"com.spotify.cache"
                                                 isDirectory:YES] URLByAppendingPathComponent:safeName isDirectory:YES];
    SCDiskCacheConfiguration *config = [[self alloc] initWithDirectoryURL:rootURL];
    config.name = safeName;
    return config;
}

+ (instancetype)configurationWithDirectoryURL:(NSURL *)directoryURL {
    return [[self alloc] initWithDirectoryURL:directoryURL];
}

- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL {
    if (!directoryURL.isFileURL || !directoryURL.path.length) {
        [NSException raise:NSInvalidArgumentException format:@"Expected a local cache directory"];
    }
    self = [super init];
    if (self) {
        _directoryURL = [directoryURL copy];
        _name = [directoryURL.lastPathComponent copy];
        _inlineThreshold = SCDiskCacheDefaultInlineThreshold;
        _sizeLimit = SCDiskCacheDefaultSizeLimit;
        _countLimit = 0;
        _defaultTTL = 0.0;
        _freeDiskSpaceLimit = SCDiskCacheDefaultFreeDiskSpaceLimit;
        _autoTrimInterval = SCDiskCacheDefaultAutoTrimInterval;
        _shouldExcludeFromBackup = YES;
    }
    return self;
}

#pragma mark - Public Methods

- (id)copyWithZone:(nullable NSZone *)zone {
    SCDiskCacheConfiguration *copy = [[[self class] allocWithZone:zone] initWithDirectoryURL:self.directoryURL];
    copy.name = self.name;
    copy.inlineThreshold = self.inlineThreshold;
    copy.sizeLimit = self.sizeLimit;
    copy.countLimit = self.countLimit;
    copy.defaultTTL = self.defaultTTL;
    copy.freeDiskSpaceLimit = self.freeDiskSpaceLimit;
    copy.autoTrimInterval = self.autoTrimInterval;
    copy.shouldExcludeFromBackup = self.shouldExcludeFromBackup;
    return copy;
}

@end

NS_ASSUME_NONNULL_END
