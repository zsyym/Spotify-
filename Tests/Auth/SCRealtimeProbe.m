#import "SCRealtimeProbe.h"
#import "SCRealtimeClient.h"
#import "SCAccountClient.h"

#import "SCListeningSession.h"
#import "SCPlaybackManager.h"

// Observe the actual session controller without outputting audio in the simulator.
@interface SCProbePlayer : NSObject
@property (nonatomic, copy) NSString *sourceIdentifier;
@property (nonatomic, strong) SCTrack *track;
@property (nonatomic, assign) BOOL wantsPlayback;
@property (nonatomic, assign) NSTimeInterval progress;
@end

@implementation SCProbePlayer

#pragma mark - Public Methods

- (void)playQueue:(NSArray *)tracks
          atIndex:(NSUInteger)index
           source:(NSString *)source
       identifier:(NSString *)identifier {
    self.sourceIdentifier = identifier;
    self.track = tracks[index];
    self.wantsPlayback = YES;
}

- (void)play {
    self.wantsPlayback = YES;
}

- (void)pause {
    self.wantsPlayback = NO;
}

- (void)seekTo:(NSTimeInterval)position {
    self.progress = position;
}

#pragma mark - Getters

- (id)snapshot {
    return self;
}

- (BOOL)hasResource {
    return YES;
}

- (BOOL)seeking {
    return NO;
}

- (SCPlaybackState)state {
    return self.wantsPlayback ? SCPlaybackPlaying : SCPlaybackPaused;
}
@end

@interface SCRealtimeClient (SCProbe)
@property (nonatomic, readonly) NSURLSessionWebSocketTask *task;
@end

@interface SCRealtimeProbe ()
@property (nonatomic, strong) SCProbePlayer *player;
@property (nonatomic, strong) NSMutableSet *events;
@property (nonatomic, copy) NSString *failure;
@property (nonatomic, strong) SCAccountClient *peer;
@end

// v1 maps HTTP errors to 9600 + status. The legacy API uses the HTTP status directly.
static NSNumber *const SCForbiddenV1 = @10003;

@implementation SCRealtimeProbe

#pragma mark - Public Methods

- (void)runWithCompletion:(void (^)(NSString *))completion {
    self.events = [NSMutableSet new];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(received:) name:SCRealtimeEvent object:nil];
    SCAccountClient *client = SCAccountClient.shared;
    NSString *account = [@"peer" stringByAppendingString:client.user[@"username"]];
    NSString *me = client.user[@"id"];
    self.peer = [SCAccountClient new];
    [self.peer registerUsername:account
                          email:@""
                       password:NSUUID.UUID.UUIDString
                     completion:^(NSDictionary *result, NSString *error) {
                         if (error) {
                             completion(@"peer failed");
                             return;
                         }
                         NSString *peerID = result[@"user"][@"id"];
                         [SCRealtimeClient.shared start];
                         dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                             [self exercise:client me:me peer:peerID account:account];
                             dispatch_async(dispatch_get_main_queue(), ^{
                                 [NSNotificationCenter.defaultCenter removeObserver:self];
                                 [SCRealtimeClient.shared stop];
                                 [SCListeningSession.shared stop];
                                 [self.peer logout];
                                 if (self.failure) {
                                     completion(self.failure);
                                     return;
                                 }
                                 [self testSecurity:client completion:completion];
                             });
                         });
                     }];
}

#pragma mark - Private Methods

- (void)testSecurity:(SCAccountClient *)client completion:(void (^)(NSString *))completion {
    NSString *account = client.user[@"username"];
    NSString *old = NSProcessInfo.processInfo.environment[@"PASSWORD"];
    [client
        securityAction:@"change-password"
                  body:@{@"oldPassword" : old, @"newPassword" : NSUUID.UUID.UUIDString}
            completion:^(NSDictionary *result, NSString *error) {
                NSString *code = result[@"recoveryCode"];
                if (error || !code.length || client.hasSession) {
                    completion(@"change password");
                    return;
                }
                [client
                    securityAction:@"reset-password"
                              body:@{@"account" : account, @"newPassword" : old, @"recoveryCode" : code}
                        completion:^(NSDictionary *reset, NSString *failure) {
                            if (failure || ![reset[@"recoveryCode"] length] || [reset[@"recoveryCode"] isEqual:code]) {
                                completion(@"reset");
                                return;
                            }
                            [client login:account
                                  password:old
                                completion:^(NSDictionary *reply, NSString *loginError) {
                                    if (loginError) {
                                        completion(@"new login");
                                        return;
                                    }
                                    [client securityAction:@"logout-all"
                                        body:@{}
                                        completion:^(NSDictionary *out, NSString *problem) {
                                            completion(!problem && !client.hasSession ? @"login" : @"logout all");
                                        }];
                                }];
                        }];
            }];
}

- (void)received:(NSNotification *)note {
    @synchronized(self.events) {
        [self.events addObject:note.userInfo[@"event"]];
    }
}

- (void)waitForPlayer:(BOOL (^)(void))condition {
    if (self.failure)
        return;
    for (int i = 0; i < 75; i++) {
        __block BOOL ready;
        dispatch_sync(dispatch_get_main_queue(), ^{
            ready = condition();
        });
        if (ready)
            return;
        [NSThread sleepForTimeInterval:0.04];
    }
    self.failure = @"player state";
}

- (void)expect:(NSString *)name {
    if (self.failure)
        return;
    for (int attempt = 0; attempt < 75; attempt++) {
        @synchronized(self.events) {
            if ([self.events containsObject:name]) {
                [self.events removeObject:name];
                return;
            }
        }
        [NSThread sleepForTimeInterval:0.04];
    }
    self.failure = name;
}

- (NSDictionary *)call:(SCAccountClient *)client
                method:(NSString *)method
                  path:(NSString *)path
                  body:(NSDictionary *)body {
    if (self.failure)
        return @{};
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSDictionary *reply;
    dispatch_async(dispatch_get_main_queue(), ^{
        [client authorizedRequest:path
                           method:method
                             body:body
                       completion:^(NSDictionary *value, NSString *error) {
                           reply = value;
                           if ([path hasPrefix:@"v1/"] && error && ![value[@"code"] isEqual:SCForbiddenV1])
                               reply = nil;
                           dispatch_semaphore_signal(done);
                       }];
    });
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC)) != 0) {
        self.failure = @"request timeout";
        return @{};
    }
    if ([path hasPrefix:@"v1/"] && reply)
        return reply;
    if (![reply[@"code"] isEqual:@200] &&
        !([reply[@"code"] isEqual:@403] && [method isEqual:@"GET"] && [path hasSuffix:@"/messages"]))
        self.failure = path;
    return reply ?: @{};
}

- (void)checkCollaboration:(SCAccountClient *)client peer:(NSString *)peerID {
    NSDictionary * (^write)(SCAccountClient *, NSDictionary *) =
        ^NSDictionary *(SCAccountClient *actor, NSDictionary *fields) {
            NSMutableDictionary *op = fields.mutableCopy;
            op[@"op_id"] = NSUUID.UUID.UUIDString;
            NSDictionary *result = [self call:actor method:@"POST" path:@"v1/me/sync" body:@{@"operations" : @[ op ]}];
            return [result[@"changes"] firstObject][@"operation"] ?: result;
        };
    NSString *pid = write(client, @{@"action" : @"create", @"title" : @"Shared"})[@"playlist_id"];
    if (!pid) {
        self.failure = @"shared create";
        return;
    }
    NSString *detail = [@"v1/playlists/" stringByAppendingString:pid];
    write(client,
          @{@"action" : @"invite", @"playlist_id" : pid, @"member_id" : peerID, @"role" : @"reader", @"version" : @1});
    NSDictionary *invites = [self call:self.peer method:@"GET" path:@"v1/me/invitations" body:nil];
    if (![[invites[@"items"] firstObject][@"playlist_id"] isEqual:pid]) {
        self.failure = @"invitation";
        return;
    }
    write(self.peer, @{@"action" : @"accept", @"playlist_id" : pid, @"version" : @2});
    NSMutableDictionary *add =
        [@{@"action" : @"add", @"tracks" : @[ @"netease:347230" ], @"playlist_id" : pid, @"version" : @3} mutableCopy];
    if (![write(self.peer, add)[@"code"] isEqual:SCForbiddenV1]) {
        self.failure = @"reader write";
        return;
    }
    write(client,
          @{@"action" : @"invite", @"playlist_id" : pid, @"member_id" : peerID, @"role" : @"editor", @"version" : @3});
    NSDictionary *playlist = [self call:self.peer method:@"GET" path:detail body:nil][@"playlist"];
    if (playlist[@"members"] || ![playlist[@"role"] isEqual:@"editor"]) {
        self.failure = @"role";
        return;
    }
    add[@"version"] = @4;
    if (![write(self.peer, add)[@"version"] isEqual:@5]) {
        self.failure = @"editor write";
        return;
    }
    write(client, @{@"action" : @"revoke", @"playlist_id" : pid, @"member_id" : peerID, @"version" : @5});
    if (![[self call:self.peer method:@"GET" path:detail body:nil][@"code"] isEqual:SCForbiddenV1])
        self.failure = @"revoked";
}

- (void)exercise:(SCAccountClient *)client me:(NSString *)me peer:(NSString *)peerID account:(NSString *)account {
    [self expect:@"auth.ok"];
    [self expect:@"pong"];
    if (self.failure)
        return;
    NSDictionary *search = [self call:client
                               method:@"GET"
                                 path:[@"api/users/search?q=" stringByAppendingString:account]
                                 body:nil];
    if (![[search[@"users"] firstObject][@"id"] isEqual:peerID]) {
        self.failure = @"search";
        return;
    }
    [self call:client method:@"POST" path:[@"api/social/follow/" stringByAppendingString:peerID] body:nil];
    [self call:self.peer method:@"POST" path:[@"api/social/follow/" stringByAppendingString:me] body:nil];
    [self expect:@"social.follow"];
    [self checkCollaboration:client peer:peerID];
    if (self.failure)
        return;
    [self call:self.peer method:@"PUT" path:@"api/status" body:@{@"text" : @"hello", @"clearAfter" : @"1h"}];
    [self expect:@"presence.update"];
    [self call:self.peer method:@"PUT" path:@"api/status/visibility" body:@{@"hidden" : @YES}];
    NSDictionary *friend = [[self call:client method:@"GET" path:@"api/social/friends"
                                  body:nil][@"friends"] firstObject];
    if (![friend[@"status"] isEqual:NSNull.null]) {
        self.failure = @"visibility";
        return;
    }
    NSString *base = @"api/dm/conversations";
    NSString *chat = [self call:client method:@"POST" path:base body:@{@"peerId" : peerID}][@"conversation"][@"id"];
    if (!chat) {
        self.failure = @"chat";
        return;
    }
    NSString *messages = [NSString stringWithFormat:@"%@/%@/messages", base, chat];
    NSDictionary *body = @{@"type" : @"text", @"clientMsgId" : NSUUID.UUID.UUIDString, @"body" : @"hi"};
    NSString *mid = [self call:client method:@"POST" path:messages body:body][@"message"][@"id"];
    [self expect:@"dm.message"];
    if (!mid || self.failure) {
        self.failure = self.failure ?: @"Missing message ID";
        return;
    }
    [self call:self.peer
        method:@"POST"
          path:[NSString stringWithFormat:@"%@/%@/read", base, chat]
          body:@{@"lastReadMessageId" : mid}];
    [self expect:@"dm.read"];
    NSDictionary *track = @{@"name" : @"Probe", @"id" : @"347230", @"duration" : @100};
    [self call:self.peer method:@"PUT" path:@"api/now-playing" body:@{@"track" : track, @"visibility" : @"friends"}];
    [self expect:@"nowplaying.update"];
    dispatch_sync(dispatch_get_main_queue(), ^{
        [SCRealtimeClient.shared.task cancel];
    });
    [self expect:@"disconnected"];
    [self call:self.peer
        method:@"POST"
          path:messages
          body:@{@"type" : @"track", @"payload" : track, @"clientMsgId" : NSUUID.UUID.UUIDString}];
    [self expect:@"auth.ok"];
    NSDictionary *missed = [self call:client
                               method:@"GET"
                                 path:[messages stringByAppendingFormat:@"?afterId=%@", mid]
                                 body:nil];
    if (![[missed[@"messages"] firstObject][@"type"] isEqual:@"track"]) {
        self.failure = @"catch up";
        return;
    }
    dispatch_semaphore_t created = dispatch_semaphore_create(0);
    __block NSDictionary *room;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.player = [SCProbePlayer new];
        [SCListeningSession.shared startWithPlayer:(SCPlaybackManager *)self.player];
        [SCListeningSession.shared enter:@{@"name" : @"Probe", @"privacy" : @"friends", @"controlMode" : @"everyone"}
                                  create:YES
                              completion:^(NSDictionary *result, NSString *error) {
                                  room = result[@"room"];
                                  dispatch_semaphore_signal(created);
                              }];
    });
    if (dispatch_semaphore_wait(created, dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC)) != 0) {
        self.failure = @"create timeout";
        return;
    }
    if (!room[@"id"]) {
        self.failure = @"room";
        return;
    }
    NSString *path = [@"api/rooms/" stringByAppendingString:room[@"id"]];
    [self call:client
        method:@"POST"
          path:messages
          body:@{
              @"type" : @"room_invite",
              @"payload" : @{@"roomId" : room[@"id"]},
              @"clientMsgId" : NSUUID.UUID.UUIDString
          }];
    [self call:self.peer method:@"POST" path:@"api/rooms/join" body:@{@"inviteCode" : room[@"inviteCode"]}];
    [self expect:@"room.member"];
    [self call:self.peer method:@"POST" path:[path stringByAppendingString:@"/queue"] body:@{@"track" : track}];
    [self expect:@"room.queue"];
    [self call:self.peer
        method:@"POST"
          path:[path stringByAppendingString:@"/playback"]
          body:@{@"action" : @"switch", @"track" : track, @"expectedVersion" : @3}];
    [self expect:@"room.state"];
    if (self.failure)
        return;
    [self waitForPlayer:^BOOL {
        return [self.player.track.identifier isEqual:@"347230"] && self.player.wantsPlayback;
    }];
    [self call:self.peer
        method:@"POST"
          path:[path stringByAppendingString:@"/playback"]
          body:@{@"action" : @"seek", @"positionMs" : @12000, @"expectedVersion" : @4}];
    [self expect:@"room.state"];
    [self waitForPlayer:^BOOL {
        return self.player.progress >= 11.9 && self.player.progress < 15;
    }];
    [self call:self.peer
        method:@"POST"
          path:[path stringByAppendingString:@"/playback"]
          body:@{@"action" : @"pause", @"expectedVersion" : @5}];
    [self expect:@"room.state"];
    [self waitForPlayer:^BOOL {
        return !self.player.wantsPlayback;
    }];
    [self call:self.peer method:@"POST" path:[path stringByAppendingString:@"/messages"] body:body];
    [self expect:@"room.chat"];
    [self call:self.peer method:@"POST" path:[path stringByAppendingString:@"/leave"] body:nil];
    [self call:client method:@"POST" path:[path stringByAppendingString:@"/leave"] body:nil];
    [self call:client method:@"POST" path:[@"api/social/block/" stringByAppendingString:peerID] body:nil];
    if (![[self call:self.peer method:@"GET" path:messages body:nil][@"code"] isEqual:@403] && !self.failure)
        self.failure = @"block";
}
@end
