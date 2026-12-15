#import "SCPlaybackStateMachine.h"

SCPlaybackTransition SCPlaybackReduce(SCPlaybackState state, BOOL wants, SCPlaybackEvent event) {
    SCPlaybackTransition result = {state, wants, YES, SCNoEffect};
    BOOL hasItem = state >= SCPlaybackPreparing && state <= SCPlaybackBuffering;
    switch (event) {
        case SCSelectTrack:
            result.wantsPlayback = YES;
            result.state = SCPlaybackResolving;
            result.effect = SCFetchResource;
            break;
        case SCResolveAgain:
            if (state == SCPlaybackIdle)
                break;
            result.state = SCPlaybackResolving;
            result.effect = SCFetchResource;
            break;
        case SCResourceExpired:
            if (!hasItem || !wants)
                break;
            result.state = SCPlaybackResolving;
            result.effect = SCRefreshResource;
            break;
        case SCResourceLoaded:
            if (state != SCPlaybackResolving)
                break;
            result.state = SCPlaybackPreparing;
            result.effect = SCPrepareItem;
            break;
        case SCResourceFailed:
        case SCItemFailed:
            if (!(event == SCResourceFailed ? state == SCPlaybackResolving : hasItem))
                break;
            result.state = SCPlaybackFailed;
            result.wantsPlayback = NO;
            result.effect = SCStopItem;
            break;
        case SCRequestPlay:
            if (wants || state == SCPlaybackIdle)
                break;
            result.wantsPlayback = YES;
            if (state == SCPlaybackEnded || state == SCPlaybackFailed) {
                result.state = SCPlaybackResolving;
                result.effect = SCFetchResource;
            } else if (hasItem)
                result.effect = SCPlayItem;
            break;
        case SCRequestPause:
            if (!wants)
                break;
            result.wantsPlayback = NO;
            if (hasItem)
                result.effect = SCPauseItem;
            break;
        case SCRequestStop:
            if (state == SCPlaybackIdle)
                break;
            result.state = SCPlaybackIdle;
            result.wantsPlayback = NO;
            result.effect = SCStopItem;
            break;
        case SCItemReady:
            if (state == SCPlaybackPreparing)
                result.state = wants ? SCPlaybackReady : SCPlaybackPaused;
            break;
        case SCItemPlaying:
        case SCItemWaiting:
            if (hasItem && wants)
                result.state = event == SCItemPlaying ? SCPlaybackPlaying : SCPlaybackBuffering;
            break;
        case SCItemPaused:
            if (hasItem) {
                result.state = SCPlaybackPaused;
                result.wantsPlayback = NO;
            }
            break;
        case SCItemEnded:
            if (!hasItem)
                break;
            result.state = SCPlaybackEnded;
            result.wantsPlayback = NO;
            if (wants)
                result.effect = SCAdvanceQueue;
            break;
        case SCRequestSeek:
            if (hasItem && state != SCPlaybackPreparing)
                result.effect = SCSeekItem;
            break;
    }
    result.accepted = result.effect != SCNoEffect || result.state != state || result.wantsPlayback != wants;
    return result;
}
