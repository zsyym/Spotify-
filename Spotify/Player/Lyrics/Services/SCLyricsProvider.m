#import "SCLyricsProvider.h"
#import "SCLRCParser.h"
#import "SCDataCache.h"

static BOOL SCReusableLyrics(SCLyricsModel *model) {
    return model.kind == SCLyricsTimed || model.kind == SCLyricsPlain || model.kind == SCLyricsInstrumental;
}

// 磁盘只接收指定类型的歌词字段，绝不序列化整份响应或播放模型。
static NSDictionary *SCLyricsFields(NSDictionary *payload) {
    if (![payload isKindOfClass:NSDictionary.class])
        return nil;
    NSMutableDictionary *fields = [NSMutableDictionary new];
    for (NSString *key in @[ @"lrc", @"yrc", @"tlyric", @"ytlrc", @"romalrc", @"yromalrc" ]) {
        if ([payload[key] isKindOfClass:NSString.class])
            fields[key] = payload[key];
    }
    if ([payload[@"nolyric"] isKindOfClass:NSNumber.class])
        fields[@"nolyric"] = payload[@"nolyric"];
    return fields.count ? fields : nil;
}

@interface SCLyricsRequest ()
@property (nonatomic, assign) NSUInteger generation;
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
@property (nonatomic, strong) SCDataCache<SCLyricsModel *> *cache;
@property (nonatomic, assign) NSUInteger generation;
@property (nonatomic, strong) dispatch_queue_t parseQueue;
@property (nonatomic, readwrite) NSUInteger cacheHits, parsedDocuments;
@end

@implementation SCLyricsProvider

#pragma mark - Lifecycle

+ (SCLyricsProvider *)sharedProvider {
    static SCLyricsProvider *provider;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SCDiskCacheConfiguration *config = [SCDiskCacheConfiguration configurationWithName:@"lyrics"];
        config.defaultTTL = 24 * 60 * 60;
        config.sizeLimit = 16 * 1024 * 1024;
        config.countLimit = 1000;
        provider = [[self alloc]
             initWithService:[SCNeteaseMusicService new]
            sourceIdentifier:[NSBundle.mainBundle objectForInfoDictionaryKey:@"SCAPIBaseURL"] ?: @"configured-api"
                   diskCache:[[SCDiskCache alloc] initWithConfiguration:config]];
    });
    return provider;
}

- (instancetype)initWithService:(id<SCMusicLyricsProviding>)service sourceIdentifier:(NSString *)source {
    return [self initWithService:service sourceIdentifier:source diskCache:nil];
}

- (instancetype)initWithService:(id<SCMusicLyricsProviding>)service
               sourceIdentifier:(NSString *)source
                      diskCache:(SCDiskCache *)disk {
    if ((self = [super init])) {
        _service = service;
        _source = source.copy;
        SCMemoryCacheConfiguration *config = [SCMemoryCacheConfiguration defaultConfiguration];
        config.name = @"com.spotify.cache.lyrics";
        config.countLimit = 32;
        config.costLimit = 4 * 1024 * 1024;
        config.defaultTTL = 30 * 60;
        config.shouldRemoveAllObjectsOnMemoryWarning = YES;
        _cache = [[SCDataCache alloc] initWithMemory:[[SCMemoryCache alloc] initWithConfiguration:config] disk:disk];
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
    [self clearCacheWithCompletion:nil];
}

- (void)clearCacheWithCompletion:(void (^)(BOOL))completion {
    self.generation++;
    [self.cache clearWithCompletion:completion];
}

- (void)measureDiskWithCompletion:(void (^)(NSUInteger, NSUInteger))completion {
    if (self.cache.disk)
        [self.cache.disk measureWithCompletion:completion];
    else
        completion(0, 0);
}

- (SCLyricsRequest *)loadTrack:(SCPlaybackTrack *)track completion:(void (^)(SCLyricsModel *))completion {
    NSAssert(NSThread.isMainThread, @"主线程创建歌词请求");
    SCLyricsRequest *request = [SCLyricsRequest new];
    NSString *key =
        [NSString stringWithFormat:@"%@|%@|yrc-lrc|v%ld", self.source, track.identifier, (long)SCLyricsParserVersion];
    request.generation = self.generation;
    NSString *source = self.source;
    __weak typeof(self) weakSelf = self;
    [self.cache objectForKey:key
        decoder:^SCLyricsModel *(NSData *data, NSUInteger *cost) {
            NSDictionary *payload = SCLyricsFields([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]);
            if (!payload)
                return nil;
            SCLyricsModel *model = [SCLRCParser parsePayload:payload
                                                     trackID:track.identifier
                                                       title:track.title
                                                      artist:track.artistName ?: track.subtitle
                                                      source:source];
            if (!SCReusableLyrics(model))
                return nil;
            *cost = model.estimatedCost;
            return model;
        }
        completion:^(SCLyricsModel *cached) {
            typeof(self) self = weakSelf;
            if (!self || request.cancelled)
                return;
            if (!cached) {
                [self fetchTrack:track request:request completion:completion];
                return;
            }
            self.cacheHits++;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!request.cancelled)
                    completion(cached);
            });
        }];
    return request;
}

#pragma mark - Private Methods

- (void)fetchTrack:(SCPlaybackTrack *)track
           request:(SCLyricsRequest *)request
        completion:(void (^)(SCLyricsModel *))completion {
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
}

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
        NSDictionary *fields = SCReusableLyrics(model) && weakSelf.cache.disk ? SCLyricsFields(payload) : nil;
        NSData *encoded = fields ? [NSJSONSerialization dataWithJSONObject:fields options:0 error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) self = weakSelf;
            if (!self || request.cancelled)
                return;
            self.parsedDocuments++;
            if (request.generation == self.generation && SCReusableLyrics(model))
                [self.cache setObject:model cost:model.estimatedCost encodedData:encoded forKey:model.cacheKey];
            [request.tasks removeAllObjects];
            completion(model);
        });
    });
}

#pragma mark - Getters

- (SCCacheStatistics *)cacheStatistics {
    return [self.cache.memory statisticsSnapshot];
}

@end
