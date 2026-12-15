#import "SCRemoteHomeProvider.h"
#import "SCNeteaseMusicService.h"
#import "SCPlaylist.h"

@interface SCControlledMusicService : NSObject <SCRecommendedPlaylistProviding>
@property (nonatomic, copy) SCRecommendPlaylistSuccessBlock success;
@property (nonatomic, copy) SCMusicServiceFailureBlock failure;
@property (nonatomic, strong) NSURLSessionTask *task;
@end

@implementation SCControlledMusicService

- (NSURLSessionTask *)fetchRecommendedPlaylistWithLimit:(NSUInteger)limit
                                                success:(SCRecommendPlaylistSuccessBlock)success
                                                failure:(SCMusicServiceFailureBlock)failure {
    NSCAssert(limit == 6, @"Expected six recommendations");
    self.success = success;
    self.failure = failure;
    // Suspended task supplies real cancellation semantics without sending a request.
    self.task = [NSURLSession.sharedSession dataTaskWithURL:[NSURL URLWithString:@"https://example.invalid/"]];
    return self.task;
}

@end

static void drainMainQueue(void) {
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        drained = YES;
    });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!drained && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    }
    NSCAssert(drained, @"Main queue stalled");
}

void SCRunHomeProviderTests(void) {
    SCControlledMusicService *service = [SCControlledMusicService new];
    SCRemoteHomeProvider *remote = [[SCRemoteHomeProvider alloc] initWithService:service];
    id<SCHomeDataProviding> source = remote;
    SCPlaylist *playlist = [SCPlaylist new];
    playlist.identifier = @"9007199254740993";
    playlist.title = @"Remote";
    playlist.artworkURL = [NSURL URLWithString:@"https://example.invalid/art.jpg"];
    __block NSArray<SCHomeSectionModel *> *result;
    __block NSError *received;
    __block NSUInteger calls = 0;
    SCHomeSectionsCompletion record = ^(NSArray *sections, NSError *error) {
        NSCAssert(NSThread.isMainThread, @"Expected main-thread delivery");
        calls++;
        result = sections;
        received = error;
    };
    [source loadSectionsWithCompletion:record];
    NSURLSessionTask *first = service.task;
    SCRecommendPlaylistSuccessBlock stale = service.success;
    [source loadSectionsWithCompletion:record];
    NSCAssert(first.state != NSURLSessionTaskStateSuspended, @"Superseded task must be cancelled");
    dispatch_group_t group = dispatch_group_create();
    dispatch_group_async(group, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        service.success(@[ playlist ]);
    });
    dispatch_group_wait(group, DISPATCH_TIME_FOREVER);
    stale(@[]);
    drainMainQueue();
    NSCAssert(calls >= 1 && !received, @"Latest load must win");
    SCHomeSectionModel *recommended = nil;
    for (SCHomeSectionModel *section in result) {
        if ([section.title isEqual:@"Public Recommendations"])
            recommended = section;
        for (id<SCMusicItem> item in section.items)
            NSCAssert(![item.identifier hasPrefix:@"local-"], @"No local fallback");
    }
    NSCAssert(recommended.items.count == 1 && recommended.items.firstObject == playlist, @"Remote identity preserved");
    [source loadSectionsWithCompletion:record];
    service.success(@[]);
    drainMainQueue();
    NSCAssert(!received && result.count >= 1, @"Empty network collections remain empty");
    NSError *expected = [NSError errorWithDomain:@"Test" code:1 userInfo:nil];
    [source loadSectionsWithCompletion:record];
    service.failure(expected);
    drainMainQueue();
    BOOL hasSectionError = NO;
    for (SCHomeSectionModel *section in result)
        hasSectionError |= section.error == expected;
    NSCAssert(!received && hasSectionError, @"Failed section retains explicit error without a Mock fallback");
    NSUInteger baseline = calls;
    [source loadSectionsWithCompletion:record];
    service.success(@[ playlist ]);
    [remote cancelLoading];
    service.failure(expected);
    drainMainQueue();
    NSCAssert(calls == baseline && service.task.state != NSURLSessionTaskStateSuspended, @"Cancelled callback escaped");
    [source loadSectionsWithCompletion:record];
    __weak SCRemoteHomeProvider *weakProvider = remote;
    remote = nil;
    source = nil;
    service.success(@[ playlist ]);
    drainMainQueue();
    NSCAssert(!weakProvider && calls == baseline && service.task.state != NSURLSessionTaskStateSuspended,
              @"Provider lifetime");
    puts("Home provider checks passed.");
}
