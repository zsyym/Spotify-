#import "SCAudioCache.h"
#import "SCDiskCache.h"
#import "SCPlaybackResource.h"

@implementation SCAudioCacheConfiguration

#pragma mark - Lifecycle

- (instancetype)init {
    if ((self = [super init])) {
        _segmentSize = 256 * 1024;
        _sizeLimit = 128 * 1024 * 1024;
        _ttl = 24 * 60 * 60;
    }
    return self;
}

@end

@implementation SCAudioCacheMetadata

#pragma mark - Lifecycle

- (instancetype)initWithIdentity:(NSString *)identity
                     contentType:(NSString *)contentType
                            etag:(NSString *)etag
                          length:(int64_t)length {
    if ((self = [super init])) {
        _identity = [SCDiskStorageMetadata
            SHA256FilenameForKey:[NSString stringWithFormat:@"%@|%@|%lld|%@", identity, contentType, length, etag]];
        _contentType = contentType.copy;
        _etag = etag.copy;
        _length = length;
    }
    return self;
}

@end

@interface SCAudioSegmentStore ()
@property (nonatomic, strong) SCDiskCache *disk;
@property (nonatomic, strong) dispatch_queue_t queue;
@property (atomic, assign, readwrite) NSUInteger generation;
@end

@implementation SCAudioSegmentStore

#pragma mark - Lifecycle

- (instancetype)initWithDisk:(SCDiskCache *)disk {
    if ((self = [super init])) {
        _disk = disk;
        _queue = dispatch_queue_create("com.spotify.audio.segments", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

#pragma mark - Public Methods

- (NSData *)dataForIdentity:(NSString *)identity range:(SCAudioByteRange *)range {
    __block NSData *result;
    dispatch_sync(self.queue, ^{
        NSString *key = [self keyForIdentity:identity range:range];
        result = [self.disk dataForKey:key];
        if (result && result.length != (NSUInteger)range.length) {
            [self.disk removeDataForKey:key];
            result = nil;
        }
    });
    return result;
}

- (void)storeData:(NSData *)data
         identity:(NSString *)identity
            range:(SCAudioByteRange *)range
       generation:(NSUInteger)generation {
    if (data.length != (NSUInteger)range.length)
        return;
    NSString *key = [self keyForIdentity:identity range:range];
    NSData *snapshot = data.copy;
    dispatch_async(self.queue, ^{
        if (self.generation == generation)
            [self.disk setData:snapshot forKey:key extendedData:nil];
    });
}

- (void)clearWithCompletion:(dispatch_block_t)completion {
    dispatch_async(self.queue, ^{
        self.generation++;
        [self.disk removeAllData];
        dispatch_async(dispatch_get_main_queue(), completion);
    });
}

- (void)measure:(void (^)(NSUInteger, NSUInteger))completion {
    dispatch_async(self.queue, ^{
        [self.disk measureWithCompletion:completion];
    });
}

#pragma mark - Private Methods

- (NSString *)keyForIdentity:(NSString *)identity range:(SCAudioByteRange *)range {
    return [NSString stringWithFormat:@"audio-v1|%@|%lld|%lld", identity, range.start, range.end];
}

@end

@implementation SCAudioCache

#pragma mark - Public Methods

+ (NSString *)identityForResource:(SCPlaybackResource *)resource url:(NSURL *)url {
    NSString *format = resource.format.lowercaseString ?: url.pathExtension.lowercaseString;
    if (resource.access != SCResourceAccessFullCandidate || resource.actualQuality == SCAudioQualityUnknown ||
        !resource.trackID.length || ![url.scheme.lowercaseString isEqual:@"https"] ||
        ![@[ @"mp3", @"m4a", @"mp4", @"aac", @"flac", @"wav" ] containsObject:format] ||
        [url.pathExtension.lowercaseString isEqual:@"m3u8"] ||
        (resource.reuseUntil && resource.reuseUntil.timeIntervalSinceNow <= 0))
        return nil;
    NSString *source = [NSBundle.mainBundle objectForInfoDictionaryKey:@"SCAPIBaseURL"] ?: @"default";
    NSArray *fields = @[
        source,
        url.host.lowercaseString ?: @"",
        url.port ?: @443,
        url.path ?: @"",
        resource.trackID,
        @(resource.actualQuality),
        format,
        resource.encoding ?: @""
    ];
    NSData *json = [NSJSONSerialization dataWithJSONObject:fields options:0 error:nil];
    return [SCDiskStorageMetadata SHA256FilenameForKey:[[NSString alloc] initWithData:json
                                                                             encoding:NSUTF8StringEncoding]];
}

#pragma mark - Getters

+ (SCAudioSegmentStore *)sharedStore {
    static SCAudioSegmentStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SCAudioCacheConfiguration *policy = [SCAudioCacheConfiguration new];
        SCDiskCacheConfiguration *config = [SCDiskCacheConfiguration configurationWithName:@"audio"];
        config.sizeLimit = policy.sizeLimit;
        config.defaultTTL = policy.ttl;
        config.inlineThreshold = 0;
        store = [[SCAudioSegmentStore alloc] initWithDisk:[[SCDiskCache alloc] initWithConfiguration:config]];
    });
    return store;
}

@end
