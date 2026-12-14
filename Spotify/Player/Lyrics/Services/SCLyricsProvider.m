#import "SCLyricsProvider.h"
#import "SCLRCParser.h"
#import "SCMemoryCache.h"

@interface SCLyricsRequest ()
@property (atomic, readwrite, getter=isCancelled) BOOL cancelled;
@property (nonatomic, strong) NSMutableArray<NSURLSessionTask *> *tasks;
@end
@implementation SCLyricsRequest

#pragma mark - Lifecycle

- (instancetype)init {
    if ((self = [super init]))
        _tasks = [NSMutableArray new];
    return self;
}

#pragma mark - Public Methods

- (void)cancel {
    NSAssert(NSThread.isMainThread, @"歌词消费请求在主线程取消");
    self.cancelled = YES;
    for (NSURLSessionTask *task in self.tasks)
        [task cancel];
    [self.tasks removeAllObjects];
}

@end
@interface SCLyricsProvider ()
@property (nonatomic, strong) id<SCMusicLyricsProviding> service;
@property (nonatomic, copy) NSString *source;
@property (nonatomic, strong) SCMemoryCache<NSString *, SCLyricsModel *> *cache;
@property (nonatomic, strong) dispatch_queue_t parseQueue;
@property (nonatomic, readwrite) NSUInteger cacheHits, parsedDocuments;
@end
@implementation SCLyricsProvider

#pragma mark - Lifecycle

+ (SCLyricsProvider *)sharedProvider {
    static SCLyricsProvider *provider;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        provider = [[self alloc]
             initWithService:[SCNeteaseMusicService new]
            sourceIdentifier:[NSBundle.mainBundle objectForInfoDictionaryKey:@"SCAPIBaseURL"] ?: @"configured-api"];
    });
    return provider;
}

- (instancetype)initWithService:(id<SCMusicLyricsProviding>)service sourceIdentifier:(NSString *)source {
    if ((self = [super init])) {
        _service = service;
        _source = source.copy;
        SCMemoryCacheConfiguration *config = [SCMemoryCacheConfiguration defaultConfiguration];
        config.name = @"com.spotify.cache.lyrics";
        config.countLimit = 32;
        config.costLimit = 4 * 1024 * 1024;
        config.defaultTTL = 30 * 60;
        config.shouldRemoveAllObjectsOnMemoryWarning = YES;
        _cache = [[SCMemoryCache alloc] initWithConfiguration:config];
        _parseQueue = dispatch_queue_create("com.spotify.lyrics.parse", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

#pragma mark - Public Methods

+ (SCLyricsRequest *)loadTrack:(SCPlaybackTrack *)track completion:(void (^)(SCLyricsModel *))completion {
    return [self.sharedProvider loadTrack:track completion:completion];
}

- (void)clearCache {
    NSAssert(NSThread.isMainThread, @"主线程管理歌词缓存");
    [self.cache removeAllObjects];
}

- (SCLyricsRequest *)loadTrack:(SCPlaybackTrack *)track completion:(void (^)(SCLyricsModel *))completion {
    NSAssert(NSThread.isMainThread, @"主线程创建歌词请求");
    SCLyricsRequest *request = [SCLyricsRequest new];
    NSString *key =
        [NSString stringWithFormat:@"%@|%@|yrc-lrc|v%ld", self.source, track.identifier, (long)SCLyricsParserVersion];
    SCLyricsModel *cached = [self.cache objectForKey:key];
    if (cached) {
        self.cacheHits++;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!request.cancelled)
                completion(cached);
        });
        return request;
    }
    __weak typeof(self) weakSelf = self;
    NSURLSessionTask *task = [self.service
        fetchLyricPayload:track.identifier
                   legacy:NO
               completion:^(NSDictionary *payload, NSError *error) {
                   typeof(self) self = weakSelf;
                   if (!self || request.cancelled)
                       return;
                   // 当前部署新版可能只返回逐字正文，旧版补充翻译/罗马音；不改接口配置。
                   BOOL auxiliaryMissing = ![payload[@"tlyric"] length] && ![payload[@"ytlrc"] length];
                   if (error || ((!payload[@"uncollected"] || ![payload[@"uncollected"] boolValue]) &&
                                 ![payload[@"nolyric"] boolValue] && auxiliaryMissing)) {
                       NSURLSessionTask *legacy = [self.service
                           fetchLyricPayload:track.identifier
                                      legacy:YES
                                  completion:^(NSDictionary *old, NSError *oldError) {
                                      if (request.cancelled)
                                          return;
                                      NSMutableDictionary *merged = [payload mutableCopy] ?: [NSMutableDictionary new];
                                      for (NSString *field in @[ @"lrc", @"tlyric", @"romalrc" ])
                                          if (![merged[field] length] && [old[field] length])
                                              merged[field] = old[field];
                                      if (!payload)
                                          for (NSString *flag in @[ @"nolyric", @"uncollected" ])
                                              if (old[flag])
                                                  merged[flag] = old[flag];
                                      [weakSelf parse:merged
                                                error:(error && oldError ? error : nil)
                                                track:track
                                              request:request
                                           completion:completion];
                                  }];
                       if (legacy)
                           [request.tasks addObject:legacy];
                   } else
                       [self parse:payload error:nil track:track request:request completion:completion];
               }];
    if (task)
        [request.tasks addObject:task];
    return request;
}

#pragma mark - Private Methods

- (void)parse:(NSDictionary *)payload
         error:(NSError *)error
         track:(SCPlaybackTrack *)track
       request:(SCLyricsRequest *)request
    completion:(void (^)(SCLyricsModel *))completion {
    if (request.cancelled)
        return;
    NSString *source = self.source;
    __weak typeof(self) weakSelf = self;
    dispatch_async(self.parseQueue, ^{
        if (request.cancelled)
            return;
        SCLyricsModel *model = error ? [[SCLyricsModel alloc] initWithTrackID:track.identifier
                                                                        title:track.title
                                                                       artist:track.artistName ?: track.subtitle
                                                                       source:source
                                                                         kind:SCLyricsRequestFailed
                                                                     metadata:@{}
                                                                        lines:@[]]
                                     : [SCLRCParser parsePayload:payload ?: @{}
                                                         trackID:track.identifier
                                                           title:track.title
                                                          artist:track.artistName ?: track.subtitle
                                                          source:source];
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) self = weakSelf;
            if (!self || request.cancelled)
                return;
            self.parsedDocuments++;
            if (model.kind == SCLyricsTimed || model.kind == SCLyricsPlain || model.kind == SCLyricsInstrumental)
                [self.cache setObject:model forKey:model.cacheKey cost:model.estimatedCost];
            [request.tasks removeAllObjects];
            completion(model);
        });
    });
}

#pragma mark - Getters

- (SCCacheStatistics *)cacheStatistics {
    return [self.cache statisticsSnapshot];
}

@end
