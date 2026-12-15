#import "SCPlaybackQueueStore.h"
@interface SCPlaybackQueueStore ()
@property (nonatomic, copy) NSURL *url;
@property (nonatomic, strong) dispatch_queue_t diskQueue;
@property (nonatomic) NSUInteger generation;
@property (nonatomic, copy) NSDictionary *latestState;
@end
@implementation SCPlaybackQueueStore

#pragma mark - Lifecycle

- (instancetype)initWithURL:(NSURL *)url {
    if ((self = [super init])) {
        _url = url.copy;
        _diskQueue = dispatch_queue_create("com.spotify.queue-store", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

#pragma mark - Public Methods

- (void)loadWithCompletion:(void (^)(NSDictionary *))completion {
    dispatch_async(self.diskQueue, ^{
        NSData *data = [NSData dataWithContentsOfURL:self.url];
        id state = data.length <= 32 * 1024 * 1024 && data
                       ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil]
                       : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            completion([state isKindOfClass:NSDictionary.class] ? state : nil);
        });
    });
}

- (void)saveState:(NSDictionary *)state {
    NSAssert(NSThread.isMainThread, @"保存请求必须串行提交");
    self.latestState = state.copy;
    NSUInteger generation = ++self.generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4), dispatch_get_main_queue(), ^{
        if (generation == self.generation)
            [self flushWithCompletion:^{
            }];
    });
}

- (void)flushWithCompletion:(dispatch_block_t)completion {
    NSAssert(NSThread.isMainThread, @"保存请求必须串行提交");
    ++self.generation;
    NSDictionary *state = self.latestState;
    dispatch_async(self.diskQueue, ^{
        NSError *error = nil;
        NSData *data = state ? [NSJSONSerialization dataWithJSONObject:state options:0 error:&error] : nil;
        if (data) {
            [NSFileManager.defaultManager createDirectoryAtURL:self.url.URLByDeletingLastPathComponent
                                   withIntermediateDirectories:YES
                                                    attributes:nil
                                                         error:&error];
            [data writeToURL:self.url options:NSDataWritingAtomic error:&error];
        }
        if (error)
            NSLog(@"[QueueStore] 保存失败：%@", error.localizedDescription);
        dispatch_async(dispatch_get_main_queue(), completion);
    });
}
@end
