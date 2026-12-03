#import <Foundation/Foundation.h>

typedef NS_ENUM(NSUInteger, SCPlaybackState) {
    SCPlaybackIdle,
    SCPlaybackResolving,
    SCPlaybackPreparing,
    SCPlaybackReady,
    SCPlaybackPlaying,
    SCPlaybackPaused,
    SCPlaybackBuffering,
    SCPlaybackEnded,
    SCPlaybackFailed
};
typedef NS_ENUM(NSUInteger, SCPlaybackEvent) {
    SCSelectTrack,
    SCResolveAgain,
    SCResourceLoaded,
    SCResourceFailed,
    SCResourceExpired,
    SCRequestPlay,
    SCRequestPause,
    SCRequestStop,
    SCItemReady,
    SCItemPlaying,
    SCItemPaused,
    SCItemWaiting,
    SCItemEnded,
    SCItemFailed,
    SCRequestSeek
};
typedef NS_ENUM(NSUInteger, SCPlaybackEffect) {
    SCNoEffect,
    SCFetchResource,
    SCRefreshResource,
    SCPrepareItem,
    SCPlayItem,
    SCPauseItem,
    SCStopItem,
    SCAdvanceQueue,
    SCSeekItem
};
typedef struct {
    SCPlaybackState state;
    BOOL wantsPlayback;
    BOOL accepted;
    SCPlaybackEffect effect;
} SCPlaybackTransition;

// 纯函数。协调层先提交结果，再执行 effect。
FOUNDATION_EXPORT SCPlaybackTransition SCPlaybackReduce(SCPlaybackState state,
                                                        BOOL wantsPlayback,
                                                        SCPlaybackEvent event);
