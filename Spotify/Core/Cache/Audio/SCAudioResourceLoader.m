#import "SCAudioResourceLoader.h"
#import "SCAudioRangeDownloader.h"

@interface SCAudioLoadingSession : NSObject
@property (nonatomic, strong) AVAssetResourceLoadingRequest *request;
@property (nonatomic, strong) SCAudioByteRange *requestedRange;
@property (nonatomic, strong) NSNumber *waitingFor;
@end

@implementation SCAudioLoadingSession

@end

@interface SCAudioSegmentJob : NSObject
@property (nonatomic, strong) SCAudioByteRange *range;
@property (nonatomic, strong) NSURLSessionDataTask *task;
@property (nonatomic, assign) NSUInteger generation;
@end

@implementation SCAudioSegmentJob

@end

@interface SCAudioResourceLoader ()
@property (nonatomic, strong) dispatch_queue_t loaderQueue;
@property (nonatomic, strong) SCAudioRangeDownloader *downloader;
@property (nonatomic, strong) SCAudioSegmentStore *store;
@property (nonatomic, strong) SCAudioCacheMetadata *metadata;
@property (nonatomic, strong) NSURLSessionDataTask *probe;
@property (nonatomic, strong) NSMutableArray<SCAudioLoadingSession *> *sessions;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, SCAudioSegmentJob *> *jobs;
@property (nonatomic, assign) int64_t segmentSize;
@property (nonatomic, assign) BOOL stopped;
@property (atomic, strong, readwrite) NSError *loadingError;
@property (atomic, assign, readwrite) NSUInteger networkBytes;
@property (atomic, assign, readwrite) NSUInteger cacheBytes;
@end

@implementation SCAudioResourceLoader

#pragma mark - Lifecycle

- (instancetype)initWithURL:(NSURL *)url
                   identity:(NSString *)identity
                      store:(SCAudioSegmentStore *)store
              configuration:(NSURLSessionConfiguration *)configuration {
    if ((self = [super init])) {
        _store = store;
        _segmentSize = [SCAudioCacheConfiguration new].segmentSize;
        _loaderQueue = dispatch_queue_create("com.spotify.audio.loader", DISPATCH_QUEUE_SERIAL);
        _downloader = [[SCAudioRangeDownloader alloc] initWithURL:url
                                                         identity:identity
                                                    configuration:configuration
                                                            queue:_loaderQueue];
        _sessions = [NSMutableArray new];
        _jobs = [NSMutableDictionary new];
        NSString *address = [@"scaudio://asset/" stringByAppendingString:NSUUID.UUID.UUIDString];
        _asset = [AVURLAsset URLAssetWithURL:[NSURL URLWithString:address] options:nil];
        [_asset.resourceLoader setDelegate:self queue:_loaderQueue];
    }
    return self;
}

- (void)dealloc {
    SCAudioRangeDownloader *downloader = _downloader;
    dispatch_async(_loaderQueue, ^{
        [downloader invalidate];
    });
}

#pragma mark - Public Methods

- (void)invalidate {
    dispatch_async(self.loaderQueue, ^{
        if (self.stopped)
            return;
        self.stopped = YES;
        [self.downloader invalidate];
        [self.jobs removeAllObjects];
        for (SCAudioLoadingSession *session in self.sessions.copy)
            [self finish:session
                   error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];
    });
}

#pragma mark - Delegate / DataSource

- (BOOL)resourceLoader:(AVAssetResourceLoader *)resourceLoader
    shouldWaitForLoadingOfRequestedResource:(AVAssetResourceLoadingRequest *)request {
    if (self.stopped || self.loadingError || ![request.request.URL.scheme isEqual:@"scaudio"])
        return NO;
    SCAudioLoadingSession *session = [SCAudioLoadingSession new];
    session.request = request;
    [self.sessions addObject:session];
    if (self.metadata)
        [self begin:session];
    else if (!self.probe)
        [self probeResource];
    return YES;
}

- (void)resourceLoader:(AVAssetResourceLoader *)resourceLoader
    didCancelLoadingRequest:(AVAssetResourceLoadingRequest *)request {
    for (SCAudioLoadingSession *session in self.sessions.copy) {
        if (session.request != request)
            continue;
        [self.sessions removeObject:session];
        if (!self.sessions.count && self.probe) {
            [self.downloader cancel:self.probe];
            self.probe = nil;
        }
        NSNumber *key = session.waitingFor;
        if (!key)
            return;
        for (SCAudioLoadingSession *other in self.sessions)
            if ([other.waitingFor isEqual:key])
                return;
        SCAudioSegmentJob *job = self.jobs[key];
        if (job.task)
            [self.downloader cancel:job.task];
        [self.jobs removeObjectForKey:key];
        return;
    }
}

#pragma mark - Private Methods

- (void)probeResource {
    __weak typeof(self) weakSelf = self;
    self.probe = [self.downloader download:[SCAudioByteRange rangeFrom:0 length:2]
                                  metadata:nil
                                  progress:nil
                                completion:^(NSData *data, SCAudioCacheMetadata *metadata, NSError *error) {
                                    typeof(self) self = weakSelf;
                                    if (!self || self.stopped)
                                        return;
                                    self.probe = nil;
                                    self.networkBytes += data.length;
                                    self.metadata = metadata;
                                    if (error)
                                        [self failAll:error];
                                    else
                                        for (SCAudioLoadingSession *session in self.sessions.copy)
                                            [self begin:session];
                                }];
}

- (void)begin:(SCAudioLoadingSession *)session {
    AVAssetResourceLoadingContentInformationRequest *info = session.request.contentInformationRequest;
    info.contentType = self.metadata.contentType;
    info.contentLength = self.metadata.length;
    info.byteRangeAccessSupported = YES;
    AVAssetResourceLoadingDataRequest *data = session.request.dataRequest;
    if (!data || data.requestedOffset == self.metadata.length) {
        [self finish:session error:nil];
        return;
    }
    int64_t start = data.requestedOffset;
    if (start >= 0 && start < self.metadata.length) {
        int64_t available = self.metadata.length - start;
        int64_t length = data.requestsAllDataToEndOfResource ? available : MIN(available, data.requestedLength);
        session.requestedRange = [SCAudioByteRange rangeFrom:start length:length];
    }
    if (!session.requestedRange) {
        [self finish:session
               error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:nil]];
        return;
    }
    [self advance:session];
}

- (void)advance:(SCAudioLoadingSession *)session {
    if (self.stopped || session.request.cancelled || session.request.finished) {
        [self.sessions removeObject:session];
        return;
    }
    int64_t cursor = session.request.dataRequest.currentOffset;
    if (cursor >= session.requestedRange.end) {
        [self finish:session error:nil];
        return;
    }
    int64_t start = cursor / self.segmentSize * self.segmentSize;
    NSNumber *key = @(start);
    session.waitingFor = key;
    if (self.jobs[key])
        return;
    SCAudioSegmentJob *job = [SCAudioSegmentJob new];
    job.range = [SCAudioByteRange rangeFrom:start length:MIN(self.segmentSize, self.metadata.length - start)];
    job.generation = self.store.generation;
    self.jobs[key] = job;
    // 每次只推进一片。磁盘查询不能挡住取消回调。
    NSString *identity = self.metadata.identity;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSData *cached = [self.store dataForIdentity:identity range:job.range];
        dispatch_async(self.loaderQueue, ^{
            if (self.jobs[key] != job)
                return;
            if (cached && self.store.generation == job.generation) {
                [self deliver:cached job:job cached:YES];
                return;
            }
            [self fetchJob:job];
        });
    });
}

- (void)fetchJob:(SCAudioSegmentJob *)job {
    __weak typeof(self) weakSelf = self;
    job.task = [self.downloader download:job.range
        metadata:self.metadata
        progress:^(NSData *prefix, NSUInteger received) {
            typeof(self) self = weakSelf;
            if (self.jobs[@(job.range.start)] != job)
                return;
            self.networkBytes += received;
            [self deliverPrefix:prefix job:job];
        }
        completion:^(NSData *data, SCAudioCacheMetadata *metadata, NSError *error) {
            typeof(self) self = weakSelf;
            if (self.jobs[@(job.range.start)] != job)
                return;
            if (error) {
                [self failAll:error];
                return;
            }
            [self.store storeData:data identity:metadata.identity range:job.range generation:job.generation];
            [self deliver:data job:job cached:NO];
        }];
}

// 最后一次交付留给完成回调，避免将截断或超长响应标记为成功。
- (void)deliverPrefix:(NSData *)prefix job:(SCAudioSegmentJob *)job {
    if (prefix.length >= (NSUInteger)job.range.length)
        return;
    int64_t end = job.range.start + (int64_t)prefix.length;
    for (SCAudioLoadingSession *session in self.sessions.copy) {
        if (![session.waitingFor isEqual:@(job.range.start)] || session.request.cancelled || session.request.finished)
            continue;
        AVAssetResourceLoadingDataRequest *request = session.request.dataRequest;
        int64_t cursor = request.currentOffset;
        if (cursor < job.range.start || cursor >= end || end >= session.requestedRange.end)
            continue;
        NSRange range = NSMakeRange(cursor - job.range.start, end - cursor);
        [request respondWithData:[prefix subdataWithRange:range]];
    }
}

- (void)deliver:(NSData *)data job:(SCAudioSegmentJob *)job cached:(BOOL)cached {
    NSNumber *key = @(job.range.start);
    [self.jobs removeObjectForKey:key];
    for (SCAudioLoadingSession *session in self.sessions.copy) {
        if (![session.waitingFor isEqual:key])
            continue;
        session.waitingFor = nil;
        if (session.request.cancelled || session.request.finished) {
            [self.sessions removeObject:session];
            continue;
        }
        AVAssetResourceLoadingDataRequest *request = session.request.dataRequest;
        int64_t cursor = request.currentOffset;
        SCAudioByteRange *remaining = [SCAudioByteRange rangeFrom:cursor length:session.requestedRange.end - cursor];
        SCAudioByteRange *slice = [remaining intersection:job.range];
        if (!slice || slice.start != cursor) {
            [self finish:session
                   error:[NSError errorWithDomain:NSURLErrorDomain
                                             code:NSURLErrorCannotDecodeContentData
                                         userInfo:nil]];
            continue;
        }
        NSData *part = [data subdataWithRange:NSMakeRange(slice.start - job.range.start, slice.length)];
        [request respondWithData:part];
        if (cached)
            self.cacheBytes += part.length;
        [self advance:session];
    }
}

- (void)failAll:(NSError *)error {
    self.loadingError = error;
    [self.jobs removeAllObjects];
    [self.downloader invalidate];
    for (SCAudioLoadingSession *session in self.sessions.copy)
        [self finish:session error:error];
}

- (void)finish:(SCAudioLoadingSession *)session error:(NSError *)error {
    [self.sessions removeObject:session];
    if (session.request.cancelled || session.request.finished)
        return;
    if (error)
        [session.request finishLoadingWithError:error];
    else
        [session.request finishLoading];
}

@end
