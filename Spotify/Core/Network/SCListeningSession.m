#import "SCListeningSession.h"
#import "SCRealtimeClient.h"
#import "SCPlaybackManager.h"
#import "SCMusicResponseMapper.h"
#import "SCLibrarySync.h"

NSNotificationName const SCRoomChanged = @"SCRoomChanged";

@interface SCListeningSession ()
@property (nonatomic, weak) SCPlaybackManager *player;
@property (nonatomic, copy) NSDictionary *room;
@property (nonatomic, strong) NSTimer *clock;
@property (nonatomic, assign) BOOL sharing;
@property (nonatomic, copy) NSString *published;
@property (nonatomic, assign) NSTimeInterval lastPublish;
@property (nonatomic, assign) NSTimeInterval lastCheck;
@property (nonatomic, assign) NSTimeInterval offset;
@property (nonatomic, assign) BOOL refreshing;
@property (nonatomic, assign) BOOL needsRefresh;
@property (nonatomic, assign) BOOL joining;
@property (nonatomic, assign) NSUInteger playbackRevision;
@end

@implementation SCListeningSession

#pragma mark - Lifecycle

+ (instancetype)shared {
    static SCListeningSession *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [self new];
    });
    return shared;
}

#pragma mark - Public Methods

+ (SCTrack *)trackFromPayload:(NSDictionary *)payload {
    if (![payload isKindOfClass:NSDictionary.class] || ![payload[@"id"] isKindOfClass:NSString.class] ||
        !SCValidIdentifier(payload[@"id"]))
        return nil;
    SCTrack *track = [SCTrack new];
    track.identifier = payload[@"id"];
    track.title = payload[@"name"] ?: @"";
    track.subtitle = payload[@"artistNames"] ?: @"";
    track.duration = [payload[@"duration"] doubleValue];
    track.artworkURL = SCArtworkURL(payload[@"coverURL"]);
    return track;
}

- (void)startWithPlayer:(SCPlaybackManager *)player {
    self.player = player;
    if (self.clock)
        return;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(receive:) name:SCRealtimeEvent object:nil];
    self.clock =
        [NSTimer scheduledTimerWithTimeInterval:5
                                        repeats:YES
                                          block:^(NSTimer *timer) {
                                              [self correctPlayback:NO];
                                              [self publishIfNeeded];
                                              if (self.room && NSDate.date.timeIntervalSince1970 - self.lastCheck >= 30)
                                                  [self refresh];
                                          }];
}

- (void)stop {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self.clock invalidate];
    self.clock = nil;
    self.player = nil;
    self.joining = self.refreshing = self.needsRefresh = self.sharing = NO;
    self.published = nil;
    self.playbackRevision++;
    self.room = nil;
}

- (void)setSharingEnabled:(BOOL)enabled completion:(SCAccountCompletion)completion {
    self.sharing = NO;
    self.published = nil;
    NSDictionary *body = @{@"visibility" : enabled ? @"friends" : @"private", @"incognito" : @(!enabled)};
    [SCAccountClient.shared authorizedRequest:@"api/now-playing"
                                       method:@"PUT"
                                         body:body
                                   completion:^(NSDictionary *result, NSString *error) {
                                       self.sharing = enabled && !error;
                                       [self publishIfNeeded];
                                       completion(result, error);
                                   }];
}

- (void)enter:(NSDictionary *)body create:(BOOL)create completion:(SCAccountCompletion)completion {
    if (self.joining || self.room) {
        completion(nil, @"Leave your current room before joining another.");
        return;
    }
    self.joining = YES;
    [SCAccountClient.shared authorizedRequest:create ? @"api/rooms" : @"api/rooms/join"
                                       method:@"POST"
                                         body:body
                                   completion:^(NSDictionary *result, NSString *error) {
                                       self.joining = NO;
                                       if (!error)
                                           [self accept:result[@"room"]];
                                       completion(result, error);
                                   }];
}

- (void)change:(NSString *)action body:(NSDictionary *)body completion:(SCAccountCompletion)completion {
    NSString *identifier = self.room[@"id"];
    if (!identifier) {
        completion(nil, @"Join a room first.");
        return;
    }
    NSString *path = [NSString stringWithFormat:@"api/rooms/%@/%@", identifier, action];
    NSMutableDictionary *params = body.mutableCopy;
    if ([action isEqual:@"playback"] || [action isEqual:@"queue"])
        params[@"expectedVersion"] = self.room[@"version"];
    [SCAccountClient.shared authorizedRequest:path
                                       method:[action hasPrefix:@"queue/"] ? @"DELETE" : @"POST"
                                         body:params
                                   completion:^(NSDictionary *result, NSString *error) {
                                       if (![identifier isEqual:self.room[@"id"]])
                                           return;
                                       if ([action isEqual:@"leave"] && !error)
                                           [self detach];
                                       else if (result[@"room"])
                                           [self accept:result[@"room"]];
                                       else if (error)
                                           [self refresh];
                                       completion(result, error);
                                   }];
}

- (void)syncPlayer {
    self.playbackRevision++;
    [self correctPlayback:YES];
}

- (void)refresh {
    if (!self.room)
        return;
    if (self.refreshing) {
        self.needsRefresh = YES;
        return;
    }
    self.refreshing = YES;
    self.lastCheck = NSDate.date.timeIntervalSince1970;
    NSString *identifier = self.room[@"id"];
    [SCAccountClient.shared
        authorizedRequest:[@"api/rooms/" stringByAppendingString:identifier]
                   method:@"GET"
                     body:nil
               completion:^(NSDictionary *result, NSString *error) {
                   self.refreshing = NO;
                   if ([identifier isEqual:self.room[@"id"]]) {
                       if (!error)
                           [self accept:result[@"room"]];
                       else if ([result[@"code"] integerValue] == 403 || [result[@"code"] integerValue] == 404)
                           [self detach];
                   }
                   if (self.needsRefresh) {
                       self.needsRefresh = NO;
                       [self refresh];
                   }
               }];
}

#pragma mark - Private Methods

- (void)publishIfNeeded {
    if (!self.sharing)
        return;
    SCPlaybackSnapshot *snapshot = self.player.snapshot;
    NSDictionary *track = self.currentTrack;
    NSString *key = [NSString stringWithFormat:@"%@-%d", track[@"id"], snapshot.playing];
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if ([key isEqual:self.published] && now - self.lastPublish < 240)
        return;
    self.published = key;
    self.lastPublish = now;
    NSDictionary *body = track ? @{
        @"track" : track,
        @"positionMs" : @((long long)(MAX(0, snapshot.progress) * 1000)),
        @"isPlaying" : @(snapshot.playing)
    }
                               : @{};
    [SCAccountClient.shared authorizedRequest:@"api/now-playing"
                                       method:@"PUT"
                                         body:body
                                   completion:^(NSDictionary *result, NSString *error) {
                                       if (error && [key isEqual:self.published])
                                           self.published = nil;
                                   }];
}

- (void)receive:(NSNotification *)note {
    NSString *event = note.userInfo[@"event"];
    NSDictionary *data = note.userInfo[@"data"];
    if ([event isEqual:@"playlist.changed"])
        [SCLibrarySync.shared refresh];
    if ([event isEqual:@"auth.ok"])
        [self refresh];
    if (![data[@"roomId"] isEqual:self.room[@"id"]])
        return;
    if ([event isEqual:@"room.closed"])
        [self detach];
    else if ([event hasPrefix:@"room."] && [data[@"version"] longLongValue] > [self.room[@"version"] longLongValue])
        [self refresh];
}

- (void)detach {
    if ([self.player.sourceIdentifier isEqual:self.source])
        [self.player pause];
    self.playbackRevision++;
    self.room = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SCRoomChanged object:self];
}

- (void)accept:(NSDictionary *)room {
    if (![room[@"members"] containsObject:SCAccountClient.shared.user[@"id"]] || [room[@"closed"] boolValue]) {
        [self detach];
        return;
    }
    if ([room[@"version"] longLongValue] < [self.room[@"version"] longLongValue])
        return;
    BOOL changed = ![room[@"version"] isEqual:self.room[@"version"]];
    BOOL playbackChanged = ![self.room[@"currentTrack"] isEqual:room[@"currentTrack"]] ||
                           ![self.room[@"isPlaying"] isEqual:room[@"isPlaying"]] ||
                           ![self.room[@"startedAtServerMs"] isEqual:room[@"startedAtServerMs"]] ||
                           ![self.room[@"pausedPositionMs"] isEqual:room[@"pausedPositionMs"]];
    self.room = room;
    self.offset = [room[@"serverTimeMs"] doubleValue] / 1000 - NSDate.date.timeIntervalSince1970;
    self.lastCheck = NSDate.date.timeIntervalSince1970;
    if (!changed)
        return;
    if (playbackChanged)
        [self syncPlayer];
    [NSNotificationCenter.defaultCenter postNotificationName:SCRoomChanged object:self];
}

- (void)correctPlayback:(BOOL)applyCommand {
    if (!self.room)
        return;
    SCTrack *track = [SCListeningSession trackFromPayload:self.room[@"currentTrack"]];
    if (!track)
        return;
    SCPlaybackManager *player = self.player;
    BOOL playing = [self.room[@"isPlaying"] boolValue];
    BOOL sameTrack =
        [player.sourceIdentifier isEqual:self.source] && [player.snapshot.track.identifier isEqual:track.identifier];
    // Drift checks must not restart audio after a local pause or interruption.
    if (!applyCommand && (!sameTrack || !playing || !player.snapshot.wantsPlayback ||
                          player.snapshot.state == SCPlaybackFailed || player.snapshot.state == SCPlaybackEnded))
        return;
    NSTimeInterval now = SCRealtimeClient.shared.connected ? SCRealtimeClient.shared.serverTime
                                                           : NSDate.date.timeIntervalSince1970 + self.offset;
    NSTimeInterval position = playing ? now - [self.room[@"startedAtServerMs"] doubleValue] / 1000
                                      : [self.room[@"pausedPositionMs"] doubleValue] / 1000;
    if (track.duration > 0 && position >= track.duration - 0.5) {
        if ([player.sourceIdentifier isEqual:self.source] && player.snapshot.wantsPlayback)
            [player pause];
        return;
    }
    if (!sameTrack || player.snapshot.state == SCPlaybackEnded || player.snapshot.state == SCPlaybackFailed) {
        [player playQueue:@[ track ] atIndex:0 source:self.room[@"name"] identifier:self.source];
    }
    if (position < 0) {
        [player pause];
        NSUInteger revision = self.playbackRevision;
        dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MIN(-position, 2) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (revision == self.playbackRevision && [player.sourceIdentifier isEqual:self.source])
                    [self correctPlayback:YES];
            });
        return;
    }
    SCPlaybackSnapshot *state = player.snapshot;
    if (state.state == SCPlaybackFailed || state.state == SCPlaybackEnded)
        return;
    if (!playing && state.wantsPlayback)
        [player pause];
    if (!state.seeking && state.hasResource && fabs(state.progress - position) > 0.6)
        [player seekTo:position];
    if (playing && !player.snapshot.wantsPlayback)
        [player play];
}

#pragma mark - Getters

- (NSString *)source {
    return [@"room:" stringByAppendingString:self.room[@"id"] ?: @""];
}

- (NSDictionary *)currentTrack {
    SCPlaybackTrack *track = self.player.snapshot.track;
    if (!track.title.length || !SCValidIdentifier(track.identifier))
        return nil;
    return @{
        @"id" : track.identifier,
        @"name" : track.title,
        @"artistNames" : track.displaySubtitle ?: @"",
        @"albumName" : track.albumTitle ?: @"",
        @"duration" : @(MAX(0, track.duration))
    };
}
@end
