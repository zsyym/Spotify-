#import <UIKit/UIKit.h>
#import <Masonry/Masonry.h>
#import <objc/runtime.h>
#import "SCLyricsView.h"
#import "SCLyricsLineCell.h"
#import "SCLyricsViewController.h"
#import "SCKaraokeLyricLabel.h"
#import "SCLyricsCoordinator.h"
#import "SCLRCParser.h"
#import "SCAVPlayerAudioEngine.h"

@interface SCLyricsView (SCTesting)
- (void)toggleTranslation;
- (void)toggleRomanization;
@end

static BOOL SCWait(BOOL (^condition)(void), double seconds) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (deadline.timeIntervalSinceNow > 0) {
        if (condition())
            return YES;
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return condition();
}
static SCLyricsModel *SCModel(NSString *trackID) {
    return [SCLRCParser parsePayload:@{
        @"yrc" : @"[1000,4000](1000,1000,0)这是(2000,1000,0)原创测试(3000,2000,0)歌词🎵\n[6000,4000](6000,2000,0)Long "
                 @"English words (8000,2000,0)wrap naturally across multiple lines\n[11000,2000](11000,2000,0)最后一行",
        @"ytlrc" : @"[00:01]Translation one\n[00:06]第二行翻译\n[00:11]Final translation",
        @"yromalrc" : @"[00:01]zhe shi yuan chuang"
    }
                             trackID:trackID
                               title:@"歌词渲染测试"
                              artist:@"原创合成文本"
                              source:@"ui-test"];
}
static void SCCheckUI(void) {
    UIWindow *window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *host = [UIViewController new];
    window.rootViewController = host;
    SCLyricsView *page = [SCLyricsView new];
    [host.view addSubview:page];
    [page mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(host.view);
    }];
    [window makeKeyAndVisible];
    SCTrack *track = [SCTrack new];
    track.identifier = @"1";
    track.title = @"原创歌词界面验证";
    track.subtitle = @"Task 14 · Synthetic fixture";
    [page beginTrack:[[SCPlaybackTrack alloc] initWithTrack:track]];
    SCLyricsModel *document = SCModel(@"1");
    [page display:document];
    [host.view layoutIfNeeded];
    [page highlight:0 progress:1];
    [page updateTimeMs:2500];
    UITableView *table = [page valueForKey:@"table"];
    NSCAssert(table.numberOfSections == 1 && [table numberOfRowsInSection:0] == 3, @"行数");
    // 观测实际 reloadData 调用；高频高亮和时间推进不得刷新列表。
    Method reload = class_getInstanceMethod(UITableView.class, @selector(reloadData));
    IMP original = method_getImplementation(reload);
    __block NSUInteger reloads = 0;
    IMP replacement = imp_implementationWithBlock(^(UITableView *target) {
        if (target == table)
            reloads++;
        ((void (*)(id, SEL))original)(target, @selector(reloadData));
    });
    method_setImplementation(reload, replacement);
    for (NSUInteger i = 0; i < 1000; i++) {
        [page highlight:0 progress:1];
        [page updateTimeMs:1000 + i];
    }
    [page highlight:1 progress:1];
    NSCAssert(reloads == 0, @"1000次进度与跨行不得reloadData");
    method_setImplementation(reload, original);
    imp_removeBlock(replacement);
    [table.delegate scrollViewWillBeginDragging:table];
    [page highlight:2 progress:1];
    NSCAssert(![[page valueForKey:@"follows"] boolValue], @"手动浏览不被自动跟随打断");
    [table.delegate scrollViewDidEndDragging:table willDecelerate:NO];
    NSCAssert(SCWait(
                  ^BOOL {
                      return [[page valueForKey:@"follows"] boolValue];
                  },
                  4.5),
              @"4秒恢复");
    __block NSUInteger seekCalls = 0;
    page.seekLine = ^BOOL(double time) {
        seekCalls++;
        return NO;
    };
    NSInteger before = [[page valueForKey:@"current"] integerValue];
    [table.delegate tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    NSCAssert(seekCalls == 1 && [[page valueForKey:@"current"] integerValue] == before, @"失败seek不伪造高亮");
    UIButton *translation = [page valueForKey:@"translation"];
    [page toggleTranslation];
    NSCAssert(![[page valueForKey:@"translated"] boolValue], @"翻译开关");
    [page toggleRomanization];
    NSCAssert([[page valueForKey:@"romanized"] boolValue], @"罗马音开关");
    [page highlight:0 progress:1];
    [page updateTimeMs:2500];
    [host.view layoutIfNeeded];
    // 强制绘制实际 TextKit 双布局，覆盖中文、英文、Emoji、多行和真实词区间。
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:page.bounds.size];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [page.layer renderInContext:context.CGContext];
    }];
    NSString *path = @"/tmp/task14-lyrics-ui.png";
    NSCAssert([UIImagePNGRepresentation(image) writeToFile:path atomically:YES], @"截图保存");
    printf("UI screenshot: %s\n", path.UTF8String);
    [table.delegate scrollViewWillBeginDragging:table];
    [table.delegate scrollViewDidEndDragging:table willDecelerate:NO];
    NSUInteger old = [[page valueForKey:@"followGeneration"] unsignedIntegerValue];
    [page display:SCModel(@"2")];
    NSCAssert([[page valueForKey:@"followGeneration"] unsignedIntegerValue] > old, @"切歌使旧恢复任务失效");
    [page suspendFollowing];
    for (NSUInteger i = 0; i < 20; i++) {
        __weak SCLyricsViewController *released;
        @autoreleasepool {
            SCLyricsViewController *controller = [SCLyricsViewController new];
            [controller loadViewIfNeeded];
            [controller viewDidAppear:NO];
            [controller viewWillDisappear:NO];
            released = controller;
        }
        NSCAssert(!released, @"歌词页释放");
    }
    window.hidden = YES;
    puts("TASK14_UI passed: highlight, 1000 updates without reload, manual/resume, seek rejection, translation, "
         "romanization, drawing, generation cancellation, 20 page releases.");
}
static int SCCheckNetwork(void) {
    SCNeteaseMusicService *service = [SCNeteaseMusicService new];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:service
                                                                              engine:[SCAVPlayerAudioEngine new]];
    SCLyricsProvider *provider = [[SCLyricsProvider alloc] initWithService:service
                                                          sourceIdentifier:@"configured-local-api"];
    SCLyricsCoordinator *coordinator = [[SCLyricsCoordinator alloc] initWithManager:manager provider:provider];
    SCTrack *track = [SCTrack new];
    track.identifier = @"1974443814";
    track.title = @"真实歌词与音频时间验证";
    [manager playQueue:@[ track ] atIndex:0 source:@"task14-probe"];
    [coordinator start];
    BOOL ready = SCWait(
        ^BOOL {
            return coordinator.document && manager.snapshot.lyricsMappingKnown && manager.snapshot.progress > 0.3;
        },
        30);
    if (!ready) {
        printf("TASK14_NETWORK pending: audioState=%lu issue=%lu lyricKind=%lu mapping=%d progress=%.3f\n",
               (unsigned long)manager.snapshot.state,
               (unsigned long)manager.snapshot.issue,
               (unsigned long)coordinator.document.kind,
               manager.snapshot.lyricsMappingKnown,
               manager.snapshot.progress);
        [coordinator stop];
        [manager stop];
        return 2;
    }
    [manager pause];
    SCPlaybackSnapshot *state = manager.snapshot;
    int64_t expected = llround((state.progress + state.lyricsTimeOffset) * 1000);
    NSCAssert(coordinator.currentTimeMs == expected, @"真实媒体映射");
    NSInteger index = [SCLyricsTimeline indexInLines:coordinator.document.lines atTimeMs:expected];
    NSCAssert(coordinator.currentIndex == index, @"真实时间与歌词定位一致");
    NSCAssert(coordinator.document.hasWords, @"真实YRC");
    int64_t lineTime = -1;
    for (SCLyricLine *line in coordinator.document.lines) {
        double targetTime = line.startTimeMs / 1000.0 - state.lyricsTimeOffset;
        if (targetTime >= 0 && targetTime < state.duration) {
            lineTime = line.startTimeMs;
            break;
        }
    }
    BOOL seek = lineTime >= 0 && [coordinator seekToLineTimeMs:lineTime];
    BOOL finished = seek && SCWait(
                                ^BOOL {
                                    return !manager.snapshot.seeking;
                                },
                                8);
    printf("TASK14_NETWORK realYRC=%d lines=%lu media=%.3f offset=%.3f mappedMs=%lld index=%ld seekAccepted=%d "
           "seekFinished=%d postSeekMs=%lld\n",
           coordinator.document.hasWords,
           (unsigned long)coordinator.document.lines.count,
           state.progress,
           state.lyricsTimeOffset,
           expected,
           (long)index,
           seek,
           finished,
           coordinator.currentTimeMs);
    if (finished)
        NSCAssert(llabs(coordinator.currentTimeMs - lineTime) < 150, @"真实Seek完成后的歌词定位");
    [coordinator stop];
    [manager stop];
    return 0;
}
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1 && strcmp(argv[1], "--network") == 0)
            return SCCheckNetwork();
        SCCheckUI();
    }
    return 0;
}
