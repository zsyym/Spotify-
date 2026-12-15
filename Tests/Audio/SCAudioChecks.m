#import "SCAVPlayerAudioEngine.h"
#import <AVFoundation/AVFoundation.h>

@interface SCProbe : NSObject <SCAudioEngineDelegate>
@property (nonatomic) NSUInteger session, ends;
@property (nonatomic) SCAudioEngineState state;
@property (nonatomic) double time, duration;
@end
@implementation SCProbe
- (void)session:(NSUInteger)session changedState:(SCAudioEngineState)state error:(NSError *)error {
    NSCAssert(NSThread.isMainThread && session == self.session, @"Stale event");
    self.state = state;
    if (state == SCAudioEngineEnded)
        self.ends++;
    if (error)
        fprintf(stderr, "error domain=%s code=%ld\n", error.domain.UTF8String, (long)error.code);
}
- (void)session:(NSUInteger)session updatedTime:(double)time duration:(double)duration {
    NSCAssert(NSThread.isMainThread && session == self.session, @"Stale clock");
    self.time = time;
    self.duration = duration;
}
@end
static BOOL waitFor(BOOL (^condition)(void), double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (end.timeIntervalSinceNow > 0) {
        @autoreleasepool {
            if (condition())
                return YES;
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        }
    }
    return condition();
}
int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc != 2)
            return 2;
        BOOL remote = strcmp(argv[1], "--network") == 0;
        NSURL *url;
        double limit = 2;
        if (remote) {
            NSURL *api = [NSURL URLWithString:@"http://127.0.0.1:3000/song/url/v1?id=347230&level=standard"];
            NSData *data = [NSData dataWithContentsOfURL:api];
            NSDictionary *response = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSDictionary *row = [response[@"data"] firstObject];
            if (![response[@"code"] isEqual:@200] || ![row[@"id"] isEqual:@347230] || ![row[@"code"] isEqual:@200] ||
                ![row[@"url"] isKindOfClass:NSString.class])
                return 3;
            url = [NSURL URLWithString:row[@"url"]];
            NSDictionary *trial = row[@"freeTrialInfo"];
            if ([trial isKindOfClass:NSDictionary.class]) {
                if (![trial[@"start"] isEqual:@0] || [trial[@"end"] doubleValue] <= 0)
                    return 4;
                limit = [trial[@"end"] doubleValue];
            } else
                limit = 0;
        } else
            url = [NSURL fileURLWithPath:@(argv[1])];
        SCAVPlayerAudioEngine *engine = [SCAVPlayerAudioEngine new];
        SCProbe *probe = [SCProbe new];
        engine.delegate = probe;
        __weak AVPlayerItem *retiredItem;
        @autoreleasepool {
            probe.session = 1;
            @autoreleasepool {
                [engine prepareURL:url trialStart:0 durationLimit:limit startTime:0 session:1];
                [engine play];
                [engine pause];
            }
            if (!waitFor(
                    ^BOOL {
                        return probe.state == SCAudioEnginePaused || probe.state == SCAudioEngineFailed;
                    },
                    25) ||
                probe.state != SCAudioEnginePaused)
                return 5;
            [engine play];
            if (!waitFor(
                    ^BOOL {
                        return probe.state == SCAudioEnginePlaying && probe.time > 0.24;
                    },
                    20))
                return 6;
            printf("Media clock advanced to %.2fs, duration %.2fs\n", probe.time, probe.duration);
            [engine pause];
            [engine seekTo:0.2];
            [engine seekTo:1.2];
            if (!waitFor(
                    ^BOOL {
                        return fabs(probe.time - 1.2) < 0.08 && probe.state == SCAudioEnginePaused;
                    },
                    3))
                return 7;
            if (!remote) {
                NSCAssert(probe.duration == limit, @"Trial duration clamped");
                [engine play];
                if (!waitFor(
                        ^BOOL {
                            return probe.ends == 1;
                        },
                        4))
                    return 8;
                // White-box check: enqueue an old Item notification just before replacement.

                @autoreleasepool {
                    AVPlayer *player = [engine valueForKey:@"player"];
                    retiredItem = player.currentItem;
                    [NSNotificationCenter.defaultCenter postNotificationName:AVPlayerItemDidPlayToEndTimeNotification
                                                                      object:player.currentItem];
                }
            }
        }
        if (!remote) {
            for (NSUInteger i = 2; i <= 20; i++) {
                @autoreleasepool {
                    probe.session = i;
                    [engine prepareURL:url trialStart:0 durationLimit:0 startTime:0 session:i];
                    [engine seekTo:0.5];
                }
            }
            if (!waitFor(
                    ^BOOL {
                        return probe.duration > 2.9 && probe.state == SCAudioEnginePaused;
                    },
                    5))
                return 9;
            if (!waitFor(
                    ^BOOL {
                        return retiredItem == nil;
                    },
                    4) ||
                probe.ends != 1)
                return 11;
            probe.session++;
            [engine prepareURL:url trialStart:1 durationLimit:1 startTime:0 session:probe.session];
            [engine play];
            if (!waitFor(
                    ^BOOL {
                        return probe.duration == 1 && probe.ends == 2;
                    },
                    4))
                return 12;
            [engine seekTo:2];
            probe.session++;
            [engine prepareURL:[NSURL fileURLWithPath:@"/dev/null"]
                    trialStart:0
                 durationLimit:0
                     startTime:0
                       session:probe.session];
            if (!waitFor(
                    ^BOOL {
                        return probe.state == SCAudioEngineFailed;
                    },
                    6))
                return 10;
        }
        [engine stop];
        puts("AVPlayer checks passed.");
    }
    return 0;
}
