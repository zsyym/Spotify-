#import "SCAccountClient.h"
#import "SCTrack.h"

@class SCPlaybackManager;

FOUNDATION_EXPORT NSNotificationName const SCRoomChanged;

@interface SCListeningSession : NSObject
@property (class, nonatomic, readonly) SCListeningSession *shared;
@property (nonatomic, copy, readonly) NSDictionary *room;
@property (nonatomic, copy, readonly) NSDictionary *currentTrack;
@property (nonatomic, assign, readonly) BOOL sharing;

+ (SCTrack *)trackFromPayload:(NSDictionary *)payload;
- (void)startWithPlayer:(SCPlaybackManager *)player;
- (void)stop;
- (void)setSharingEnabled:(BOOL)enabled completion:(SCAccountCompletion)completion;
- (void)enter:(NSDictionary *)body create:(BOOL)create completion:(SCAccountCompletion)completion;
- (void)change:(NSString *)action body:(NSDictionary *)body completion:(SCAccountCompletion)completion;
- (void)refresh;
- (void)syncPlayer;
@end
