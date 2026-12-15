#import "SCPlaybackStateMachine.h"

void SCRunPlaybackTransitionTests(void) {
    typedef struct {
        SCPlaybackState before;
        BOOL intent;
        SCPlaybackEvent event;
        SCPlaybackState after;
        BOOL nextIntent;
        SCPlaybackEffect effect;
        BOOL accepted;
    } Example;
    const Example examples[] = {
        {SCPlaybackIdle, NO, SCSelectTrack, SCPlaybackResolving, YES, SCFetchResource, YES},
        {SCPlaybackResolving, YES, SCRequestPause, SCPlaybackResolving, NO, SCNoEffect, YES},
        {SCPlaybackResolving, NO, SCResourceLoaded, SCPlaybackPreparing, NO, SCPrepareItem, YES},
        {SCPlaybackPreparing, YES, SCItemReady, SCPlaybackReady, YES, SCNoEffect, YES},
        {SCPlaybackReady, YES, SCItemReady, SCPlaybackReady, YES, SCNoEffect, NO},
        {SCPlaybackPreparing, YES, SCItemPlaying, SCPlaybackPlaying, YES, SCNoEffect, YES},
        {SCPlaybackPlaying, YES, SCRequestPause, SCPlaybackPlaying, NO, SCPauseItem, YES},
        {SCPlaybackPlaying, NO, SCItemPaused, SCPlaybackPaused, NO, SCNoEffect, YES},
        {SCPlaybackBuffering, YES, SCItemPlaying, SCPlaybackPlaying, YES, SCNoEffect, YES},
        {SCPlaybackPaused, NO, SCItemWaiting, SCPlaybackPaused, NO, SCNoEffect, NO},
        {SCPlaybackPaused, NO, SCItemPlaying, SCPlaybackPaused, NO, SCNoEffect, NO},
        {SCPlaybackPaused, NO, SCRequestSeek, SCPlaybackPaused, NO, SCSeekItem, YES},
        {SCPlaybackPlaying, YES, SCItemEnded, SCPlaybackEnded, NO, SCAdvanceQueue, YES},
        {SCPlaybackEnded, NO, SCItemEnded, SCPlaybackEnded, NO, SCNoEffect, NO},
        {SCPlaybackFailed, NO, SCItemReady, SCPlaybackFailed, NO, SCNoEffect, NO},
        {SCPlaybackFailed, NO, SCRequestPlay, SCPlaybackResolving, YES, SCFetchResource, YES},
        {SCPlaybackResolving, YES, SCItemFailed, SCPlaybackResolving, YES, SCNoEffect, NO},
        {SCPlaybackReady, YES, SCResourceFailed, SCPlaybackReady, YES, SCNoEffect, NO},
        {SCPlaybackPlaying, YES, SCResourceExpired, SCPlaybackResolving, YES, SCRefreshResource, YES},
        {SCPlaybackPaused, NO, SCResourceExpired, SCPlaybackPaused, NO, SCNoEffect, NO},
        {SCPlaybackResolving, YES, SCRequestStop, SCPlaybackIdle, NO, SCStopItem, YES}};
    for (NSUInteger i = 0; i < sizeof(examples) / sizeof(Example); i++) {
        Example e = examples[i];
        SCPlaybackTransition t = SCPlaybackReduce(e.before, e.intent, e.event);
        NSCAssert(
            t.state == e.after && t.wantsPlayback == e.nextIntent && t.effect == e.effect && t.accepted == e.accepted,
            @"转换表第 %lu 行不匹配",
            (unsigned long)i);
    }
    puts("Playback transition table (21 cases) passed.");
}
