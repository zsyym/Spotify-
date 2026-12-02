#import "SCTrack.h"
#import "SCPlaybackStateMachine.h"
#import "SCPlaybackResource.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SCPlaybackMode) {
    SCPlaybackModeSequential,
    SCPlaybackModeShuffle,
    SCPlaybackModeRepeatAll,
    SCPlaybackModeRepeatOne
};

typedef NS_ENUM(NSUInteger, SCPlaybackIssue) {
    SCPlaybackIssueNone,
    SCPlaybackIssueNetwork,
    SCPlaybackIssueTimeout,
    SCPlaybackIssueResource,
    SCPlaybackIssueUnavailable,
    SCPlaybackIssuePermission,
    SCPlaybackIssueAddress,
    SCPlaybackIssuePreparing,
    SCPlaybackIssuePlayback,
    SCPlaybackIssueSeek,
    SCPlaybackIssueAudioSession,
    SCPlaybackIssueUnknown
};

@interface SCPlaybackTrack : NSObject
@property (nonatomic, copy, readonly) NSString *identifier, *title, *subtitle, *artworkName;
@property (nonatomic, copy, readonly, nullable) NSURL *artworkURL;
@property (nonatomic, copy, readonly, nullable) NSString *artistName, *artistIdentifier, *albumIdentifier, *albumTitle;
@property (nonatomic, readonly) NSTimeInterval duration;
@property (nonatomic, copy, readonly) NSString *displaySubtitle;
- (instancetype)initWithTrack:(SCTrack *)track;
@end

@class SCPlaybackQueueSnapshot;

@interface SCPlaybackSnapshot : NSObject
@property (nonatomic, strong, readonly) SCPlaybackQueueSnapshot *queueSnapshot;
@property (nonatomic, copy, readonly) NSArray<SCPlaybackTrack *> *queue;
@property (nonatomic, assign, readonly) NSUInteger index;
@property (nonatomic, strong, readonly, nullable) SCPlaybackTrack *track;
@property (nonatomic, copy, readonly) NSString *source;
@property (nonatomic, assign, readonly) BOOL playing;
@property (nonatomic, assign, readonly) BOOL wantsPlayback;
@property (nonatomic, copy, readonly, nullable) NSString *statusMessage;
@property (nonatomic, assign, readonly) NSTimeInterval progress;
@property (nonatomic, assign, readonly) NSTimeInterval duration;
@property (nonatomic, assign, readonly) SCPlaybackMode mode;
@property (nonatomic, assign, readonly) BOOL favorite;
@property (nonatomic, readonly) SCPlaybackState state;
@property (nonatomic, readonly) SCPlaybackIssue issue;
@property (nonatomic, readonly) NSUInteger sessionID, version;
@property (nonatomic, readonly) BOOL seeking, hasResource;
@property (nonatomic, readonly) SCAudioQuality actualQuality;
@property (nonatomic, readonly) SCResourceAccess access;
@property (nonatomic, copy, readonly, nullable) NSNumber *bitrate;
@property (nonatomic, copy, readonly, nullable) NSString *sourceIdentifier;
- (instancetype)initWithQueue:(NSArray<SCPlaybackTrack *> *)queue
                        index:(NSUInteger)index
                       source:(NSString *)source
                        state:(SCPlaybackState)state
                      session:(NSUInteger)session
                      version:(NSUInteger)version
                        issue:(SCPlaybackIssue)issue
                      seeking:(BOOL)seeking
                     resource:(nullable SCPlaybackResource *)resource
             sourceIdentifier:(nullable NSString *)sourceIdentifier
                wantsPlayback:(BOOL)wantsPlayback
                     duration:(NSTimeInterval)duration
                statusMessage:(nullable NSString *)statusMessage
                     progress:(NSTimeInterval)progress
                         mode:(SCPlaybackMode)mode
                     favorite:(BOOL)favorite
                queueSnapshot:(nullable SCPlaybackQueueSnapshot *)queueSnapshot;
@end

NS_ASSUME_NONNULL_END
