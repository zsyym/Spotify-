#import "SCAudioRangeDownloader.h"

@interface SCAudioTransfer : NSObject
@property (nonatomic, strong) SCAudioByteRange *range;
@property (nonatomic, strong) SCAudioCacheMetadata *metadata;
@property (nonatomic, strong) NSMutableData *buffer;
@property (nonatomic, copy) SCAudioRangeProgress progress;
@property (nonatomic, copy) SCAudioRangeCompletion completion;
@end

@implementation SCAudioTransfer

@end

@interface SCAudioRangeDownloader () <NSURLSessionDataDelegate>
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, copy) NSURL *url;
@property (nonatomic, copy) NSString *identity;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, SCAudioTransfer *> *transfers;
@end

@implementation SCAudioRangeDownloader

#pragma mark - Lifecycle

- (instancetype)initWithURL:(NSURL *)url
                   identity:(NSString *)identity
              configuration:(NSURLSessionConfiguration *)configuration
                      queue:(dispatch_queue_t)queue {
    if ((self = [super init])) {
        _url = url.copy;
        _identity = identity.copy;
        _transfers = [NSMutableDictionary new];
        NSOperationQueue *operations = [NSOperationQueue new];
        operations.maxConcurrentOperationCount = 1;
        operations.underlyingQueue = queue;
        NSURLSessionConfiguration *policy = configuration.copy;
        policy.URLCache = nil;
        policy.HTTPCookieStorage = nil;
        policy.URLCredentialStorage = nil;
        policy.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        policy.timeoutIntervalForRequest = 15;
        policy.timeoutIntervalForResource = 45;
        _session = [NSURLSession sessionWithConfiguration:policy delegate:self delegateQueue:operations];
    }
    return self;
}

#pragma mark - Public Methods

- (NSURLSessionDataTask *)download:(SCAudioByteRange *)range
                          metadata:(SCAudioCacheMetadata *)metadata
                          progress:(SCAudioRangeProgress)progress
                        completion:(SCAudioRangeCompletion)completion {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:self.url];
    [request setValue:range.rangeHeader forHTTPHeaderField:@"Range"];
    [request setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
    if (metadata)
        [request setValue:metadata.etag forHTTPHeaderField:@"If-Range"];
    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:request];
    SCAudioTransfer *transfer = [SCAudioTransfer new];
    transfer.range = range;
    transfer.metadata = metadata;
    transfer.progress = progress;
    transfer.completion = completion;
    self.transfers[@(task.taskIdentifier)] = transfer;
    [task resume];
    return task;
}

- (void)cancel:(NSURLSessionDataTask *)task {
    [self.transfers removeObjectForKey:@(task.taskIdentifier)];
    [task cancel];
}

- (void)invalidate {
    [self.transfers removeAllObjects];
    [self.session invalidateAndCancel];
}

#pragma mark - Delegate / DataSource

- (void)URLSession:(NSURLSession *)session
                          task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response
                    newRequest:(NSURLRequest *)request
             completionHandler:(void (^)(NSURLRequest *))completionHandler {
    // 重定向交给系统直连，避免跨来源复用验证器。
    completionHandler(nil);
}

- (void)URLSession:(NSURLSession *)session
              dataTask:(NSURLSessionDataTask *)task
    didReceiveResponse:(NSURLResponse *)response
     completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    SCAudioTransfer *transfer = self.transfers[@(task.taskIdentifier)];
    NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (id)response : nil;
    SCAudioCacheMetadata *metadata = transfer ? [self validateResponse:http transfer:transfer] : nil;
    if (!metadata) {
        completionHandler(NSURLSessionResponseCancel);
        if (transfer) {
            [self.transfers removeObjectForKey:@(task.taskIdentifier)];
            NSInteger code = http.statusCode == 401 || http.statusCode == 403 ? NSURLErrorUserAuthenticationRequired
                                                                              : NSURLErrorBadServerResponse;
            transfer.completion(nil, nil, [NSError errorWithDomain:NSURLErrorDomain code:code userInfo:nil]);
        }
        return;
    }
    transfer.metadata = metadata;
    transfer.buffer = [NSMutableData new];
    completionHandler(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    SCAudioTransfer *transfer = self.transfers[@(task.taskIdentifier)];
    if (!transfer)
        return;
    if (!transfer.buffer || data.length > (NSUInteger)transfer.range.length - transfer.buffer.length) {
        [self cancel:task];
        transfer.completion(
            nil, nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotDecodeContentData userInfo:nil]);
        return;
    }
    [transfer.buffer appendData:data];
    if (transfer.progress)
        transfer.progress(transfer.buffer, data.length);
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    SCAudioTransfer *transfer = self.transfers[@(task.taskIdentifier)];
    if (!transfer)
        return;
    [self.transfers removeObjectForKey:@(task.taskIdentifier)];
    if (!error && transfer.buffer.length != (NSUInteger)transfer.range.length)
        error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:nil];
    transfer.completion(error ? nil : transfer.buffer.copy, error ? nil : transfer.metadata, error);
}

#pragma mark - Private Methods

- (SCAudioCacheMetadata *)validateResponse:(NSHTTPURLResponse *)response transfer:(SCAudioTransfer *)transfer {
    if (response.statusCode != 206)
        return nil;
    NSString *encoding = [response valueForHTTPHeaderField:@"Content-Encoding"].lowercaseString;
    NSString *control = [response valueForHTTPHeaderField:@"Cache-Control"].lowercaseString;
    if ((encoding.length && ![encoding isEqual:@"identity"]) || [control containsString:@"no-store"] ||
        [control containsString:@"private"] || [control containsString:@"no-cache"])
        return nil;
    NSString *etag = [response valueForHTTPHeaderField:@"ETag"];
    if (etag.length < 3 || ![etag hasPrefix:@"\""] || ![etag hasSuffix:@"\""])
        return nil;
    for (NSUInteger i = 1; i + 1 < etag.length; i++) {
        unichar ch = [etag characterAtIndex:i];
        if (ch < 0x21 || ch == '"' || ch == 0x7f || ch > 0xff)
            return nil;
    }
    NSString *header = [response valueForHTTPHeaderField:@"Content-Range"];
    SCAudioByteRange *range = transfer.range;
    NSString *prefix = [NSString stringWithFormat:@"bytes %lld-%lld/", range.start, range.end - 1];
    if (![header.lowercaseString hasPrefix:prefix])
        return nil;
    NSString *total = [header substringFromIndex:prefix.length];
    int64_t length = total.longLongValue;
    if (length < range.end || ![total isEqual:@(length).stringValue] ||
        (response.expectedContentLength >= 0 && response.expectedContentLength != range.length))
        return nil;
    NSDictionary *types = @{
        @"audio/mpeg" : @"public.mp3",
        @"audio/mp3" : @"public.mp3",
        @"audio/mp4" : @"public.mpeg-4-audio",
        @"audio/x-m4a" : @"public.mpeg-4-audio",
        @"audio/aac" : @"public.aac-audio",
        @"audio/flac" : @"org.xiph.flac",
        @"audio/wav" : @"com.microsoft.waveform-audio",
        @"audio/x-wav" : @"com.microsoft.waveform-audio"
    };
    NSString *type = types[response.MIMEType.lowercaseString ?: @""];
    if (!type)
        return nil;
    SCAudioCacheMetadata *expected = transfer.metadata;
    if (expected) {
        if (![expected.etag isEqual:etag] || length != expected.length || ![type isEqual:expected.contentType])
            return nil;
        return expected;
    }
    return [[SCAudioCacheMetadata alloc] initWithIdentity:self.identity contentType:type etag:etag length:length];
}

@end
