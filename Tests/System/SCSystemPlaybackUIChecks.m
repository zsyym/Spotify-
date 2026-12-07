#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import "SCSystemPlaybackCoordinator.h"
#import "SCNeteaseMusicService.h"
#import "SCAVPlayerAudioEngine.h"
@interface SCSystemPlaybackCoordinator (Testing)
- (void)render:(SCPlaybackSnapshot *)state force:(BOOL)force;
@end
@interface SCSystemSnapshotManager : SCPlaybackManager
@property (nonatomic, strong) SCPlaybackSnapshot *testState;
@end
@implementation SCSystemSnapshotManager
- (SCPlaybackSnapshot *)snapshot {
    return self.testState ?: [super snapshot];
}
@end
static SCPlaybackSnapshot *SCState(NSArray *tracks, double time, BOOL playing, NSUInteger version) {
    SCPlaybackSnapshot *s = [[SCPlaybackSnapshot alloc] initWithQueue:tracks
                                                                index:0
                                                               source:@"测试"
                                                                state:playing ? SCPlaybackPlaying : SCPlaybackPaused
                                                              session:1
                                                              version:version
                                                                issue:SCPlaybackIssueNone
                                                              seeking:NO
                                                             resource:nil
                                                     sourceIdentifier:nil
                                                        wantsPlayback:playing
                                                             duration:120
                                                        statusMessage:nil
                                                             progress:time
                                                                 mode:SCPlaybackModeSequential
                                                             favorite:NO
                                                        queueSnapshot:nil];
    [s setValue:@1 forKey:@"playbackRate"];
    return s;
}
int main(void) {
    @autoreleasepool {
        SCSystemSnapshotManager *manager =
            [[SCSystemSnapshotManager alloc] initWithResourceProvider:[SCNeteaseMusicService new]
                                                               engine:[SCAVPlayerAudioEngine new]];
        SCTrack *track = [SCTrack new];
        track.identifier = @"1";
        track.title = @"系统元数据测试";
        track.subtitle = @"原创测试";
        NSArray *tracks = @[ [[SCPlaybackTrack alloc] initWithTrack:track] ];
        manager.testState = SCState(tracks, 1, YES, 1);
        SCSystemPlaybackCoordinator *system = [[SCSystemPlaybackCoordinator alloc] initWithManager:manager];
        [system start];
        [system start];
        NSCAssert([[system valueForKey:@"targets"] count] == 8, @"重复启动不得重复注册");
        NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
        NSCAssert([info[MPMediaItemPropertyTitle] isEqual:track.title], @"标题来自真实快照");
        NSCAssert([info[MPMediaItemPropertyPlaybackDuration] doubleValue] == 120, @"媒体时长");
        NSCAssert([info[MPNowPlayingInfoPropertyPlaybackRate] doubleValue] == 1, @"实际播放速率");
        [system render:SCState(tracks, 1.2, YES, 2) force:NO];
        NSCAssert([MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime]
                      doubleValue] == 1,
                  @"周期时间不能重建完整字典");
        [system render:SCState(tracks, 1.2, NO, 3) force:NO];
        NSCAssert([MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate]
                      doubleValue] == 0,
                  @"暂停速率为零");
        [system stop];
        NSCAssert([[system valueForKey:@"targets"] count] == 0, @"移除所有命令token");
        NSCAssert(MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo == nil, @"退出适配器清除系统信息");
        __weak SCSystemPlaybackCoordinator *released;
        @autoreleasepool {
            SCSystemPlaybackCoordinator *c = [[SCSystemPlaybackCoordinator alloc] initWithManager:manager];
            [c start];
            [c stop];
            released = c;
        }
        NSCAssert(!released, @"没有block循环引用");
        puts("TASK15_SYSTEM_UI passed: idempotent 8 handlers, metadata, duration, actual rate, throttling, pause, "
             "cleanup and release.");
    }
    return 0;
}
