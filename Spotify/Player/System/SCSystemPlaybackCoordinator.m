#import "SCSystemPlaybackCoordinator.h"
#import "SCArtworkCache.h"
#import "SCImagePlaceholder.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <UIKit/UIKit.h>

@interface SCSystemPlaybackCoordinator ()
@property (nonatomic, strong) SCPlaybackManager *manager;
@property (nonatomic, strong) SCPlaybackObservation *observation;
@property (nonatomic, strong) NSMutableArray *commands, *targets;
@property (nonatomic, strong) id<SDWebImageOperation> artworkTask;
@property (nonatomic, strong) MPMediaItemArtwork *artwork;
@property (nonatomic, strong) SCPlaybackSnapshot *lastPublished;
@property (nonatomic, copy) NSString *artworkIdentity;
@property (nonatomic) NSUInteger artworkGeneration;
@property (nonatomic) CFTimeInterval lastCalibration;
@property (atomic) BOOL started;
@property (atomic) NSUInteger commandGeneration;
@property (nonatomic) BOOL servicesLost;
@property (atomic) BOOL acceptsCommands;
@end
@implementation SCSystemPlaybackCoordinator
#pragma mark - Lifecycle

- (instancetype)initWithManager:(SCPlaybackManager *)manager {
    if ((self = [super init])) {
        _manager = manager;
        _commands = [NSMutableArray new];
        _targets = [NSMutableArray new];
    }
    return self;
}

- (void)dealloc {
    [self stop];
}

#pragma mark - Public Methods

- (void)start {
    NSAssert(NSThread.isMainThread, @"系统播放适配器在主线程启动");
    if (self.started)
        return;
    self.started = YES;
    self.commandGeneration++;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[
             AVAudioSessionInterruptionNotification,
             AVAudioSessionRouteChangeNotification,
             AVAudioSessionMediaServicesWereLostNotification,
             AVAudioSessionMediaServicesWereResetNotification
         ])
        [center addObserver:self selector:@selector(systemNotification:) name:name object:nil];
    MPRemoteCommandCenter *remote = MPRemoteCommandCenter.sharedCommandCenter;
    [self registerCommand:remote.playCommand action:@"play"];
    [self registerCommand:remote.pauseCommand action:@"pause"];
    [self registerCommand:remote.togglePlayPauseCommand action:@"toggle"];
    [self registerCommand:remote.nextTrackCommand action:@"next"];
    [self registerCommand:remote.previousTrackCommand action:@"previous"];
    [self registerCommand:remote.changePlaybackPositionCommand action:@"seek"];
    [self registerCommand:remote.changeShuffleModeCommand action:@"shuffle"];
    [self registerCommand:remote.changeRepeatModeCommand action:@"repeat"];
    __weak typeof(self) weakSelf = self;
    self.observation =
        [[SCPlaybackObservation alloc] initWithManager:self.manager
                                               handler:^(SCPlaybackSnapshot *state, SCPlaybackChanges changes) {
                                                   [weakSelf render:state force:NO];
                                               }];
    self.observation.deliversInBackground = YES;
}

- (void)stop {
    if (!self.started)
        return;
    self.started = NO;
    self.commandGeneration++;
    [self.observation invalidate];
    self.observation = nil;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    for (NSUInteger i = 0; i < self.commands.count; i++)
        [self.commands[i] removeTarget:self.targets[i]];
    [self.commands removeAllObjects];
    [self.targets removeAllObjects];
    [self.artworkTask cancel];
    self.artworkTask = nil;
    self.artworkGeneration++;
    self.artworkIdentity = nil;
    self.artwork = nil;
    self.lastPublished = nil;
    MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = nil;
}

#pragma mark - Private Methods

- (void)registerCommand:(MPRemoteCommand *)command action:(NSString *)action {
    NSUInteger generation = self.commandGeneration;
    __weak typeof(self) weakSelf = self;
    id target = [command addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        typeof(self) self = weakSelf;
        if (!self || !self.started)
            return MPRemoteCommandHandlerStatusCommandFailed;
        if (!self.acceptsCommands)
            return MPRemoteCommandHandlerStatusNoSuchContent;
        // 系统回调线程不作假设；返回成功表示事件已接受，异步结果由快照公布。
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.started && self.commandGeneration == generation)
                [self handleAction:action event:event];
        });
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [self.commands addObject:command];
    [self.targets addObject:target];
}

- (void)handleAction:(NSString *)action event:(MPRemoteCommandEvent *)event {
    SCPlaybackSnapshot *state = self.manager.snapshot;
    if (!state.track)
        return;
    if ([action isEqual:@"play"])
        [self.manager play];
    else if ([action isEqual:@"pause"])
        [self.manager pause];
    else if ([action isEqual:@"toggle"])
        [self.manager togglePlayback];
    else if ([action isEqual:@"next"] && (self.manager.queueSnapshot.upcomingItems.count ||
                                          (self.manager.queueSnapshot.repeatMode == SCRepeatModeAll &&
                                           self.manager.queueSnapshot.orderedItems.count)))
        [self.manager skipBy:1];
    else if ([action isEqual:@"previous"] && (self.manager.queueSnapshot.canGoBack || state.progress > 3))
        [self.manager skipBy:-1];
    else if ([action isEqual:@"seek"] && [event isKindOfClass:MPChangePlaybackPositionCommandEvent.class]) {
        double position = ((MPChangePlaybackPositionCommandEvent *)event).positionTime;
        if (state.hasResource && state.duration > 0 && isfinite(position) && position >= 0 &&
            position <= state.duration)
            [self.manager seekTo:position];
    } else if ([action isEqual:@"shuffle"] && [event isKindOfClass:MPChangeShuffleModeCommandEvent.class]) {
        [self.manager
            setSystemShuffleEnabled:((MPChangeShuffleModeCommandEvent *)event).shuffleType != MPShuffleTypeOff];
    } else if ([action isEqual:@"repeat"] && [event isKindOfClass:MPChangeRepeatModeCommandEvent.class]) {
        MPRepeatType type = ((MPChangeRepeatModeCommandEvent *)event).repeatType;
        [self.manager setSystemRepeatMode:type == MPRepeatTypeOne   ? SCRepeatModeOne
                                          : type == MPRepeatTypeAll ? SCRepeatModeAll
                                                                    : SCRepeatModeOff];
    }
}

- (void)systemNotification:(NSNotification *)notification {
    NSUInteger generation = self.commandGeneration;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.started || generation != self.commandGeneration)
            return;
        if ([notification.name isEqual:AVAudioSessionInterruptionNotification]) {
            NSNumber *type = notification.userInfo[AVAudioSessionInterruptionTypeKey];
            if (![type isKindOfClass:NSNumber.class])
                return;
            if (type.unsignedIntegerValue == AVAudioSessionInterruptionTypeBegan)
                [self.manager beginSystemInterruption];
            else if (type.unsignedIntegerValue == AVAudioSessionInterruptionTypeEnded)
                [self.manager
                    endSystemInterruptionShouldResume:([notification.userInfo[AVAudioSessionInterruptionOptionKey]
                                                           unsignedIntegerValue] &
                                                       AVAudioSessionInterruptionOptionShouldResume) != 0];
        } else if ([notification.name isEqual:AVAudioSessionRouteChangeNotification]) {
            if ([notification.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue] !=
                AVAudioSessionRouteChangeReasonOldDeviceUnavailable)
                return;
            AVAudioSessionRouteDescription *previous = notification.userInfo[AVAudioSessionRouteChangePreviousRouteKey];
            BOOL privateOutput = NO;
            for (AVAudioSessionPortDescription *port in previous.outputs)
                privateOutput |= [@[
                    AVAudioSessionPortHeadphones,
                    AVAudioSessionPortBluetoothA2DP,
                    AVAudioSessionPortBluetoothHFP,
                    AVAudioSessionPortBluetoothLE
                ] containsObject:port.portType];
            BOOL speaker = NO;
            for (AVAudioSessionPortDescription *port in AVAudioSession.sharedInstance.currentRoute.outputs)
                speaker |= [@[ AVAudioSessionPortBuiltInSpeaker, AVAudioSessionPortBuiltInReceiver ]
                    containsObject:port.portType];
            if (privateOutput && (speaker || AVAudioSession.sharedInstance.currentRoute.outputs.count == 0))
                [self.manager pause];
        } else if ([notification.name isEqual:AVAudioSessionMediaServicesWereLostNotification]) {
            if (!self.servicesLost) {
                self.servicesLost = YES;
                self.acceptsCommands = NO;
                [self.manager resetSystemMediaServices];
                [self.manager beginSystemInterruption];
            }
        } else if ([notification.name isEqual:AVAudioSessionMediaServicesWereResetNotification]) {
            self.servicesLost = NO;
            [self.manager resetSystemMediaServices];
        }
    });
}

- (void)render:(SCPlaybackSnapshot *)state force:(BOOL)force {
    MPRemoteCommandCenter *remote = MPRemoteCommandCenter.sharedCommandCenter;
    BOOL available = state.track != nil && !self.servicesLost;
    self.acceptsCommands = available && !self.servicesLost;
    remote.playCommand.enabled = available;
    remote.pauseCommand.enabled = available;
    remote.togglePlayPauseCommand.enabled = available;
    remote.nextTrackCommand.enabled = available && (self.manager.queueSnapshot.upcomingItems.count > 0 ||
                                                    (self.manager.queueSnapshot.repeatMode == SCRepeatModeAll &&
                                                     self.manager.queueSnapshot.orderedItems.count > 0));
    remote.previousTrackCommand.enabled = available && (self.manager.queueSnapshot.canGoBack || state.progress > 3);
    remote.changePlaybackPositionCommand.enabled =
        state.hasResource && state.duration > 0 && state.state != SCPlaybackFailed;
    remote.changeShuffleModeCommand.enabled = available;
    remote.changeRepeatModeCommand.enabled = available;
    remote.changeShuffleModeCommand.currentShuffleType =
        self.manager.queueSnapshot.shuffleEnabled ? MPShuffleTypeItems : MPShuffleTypeOff;
    remote.changeRepeatModeCommand.currentRepeatType =
        self.manager.queueSnapshot.repeatMode == SCRepeatModeOne   ? MPRepeatTypeOne
        : self.manager.queueSnapshot.repeatMode == SCRepeatModeAll ? MPRepeatTypeAll
                                                                   : MPRepeatTypeOff;
    NSString *identity = state.track ? [NSString stringWithFormat:@"%@|%lu|%@",
                                                                  state.track.identifier,
                                                                  (unsigned long)state.sessionID,
                                                                  state.track.artworkURL.absoluteString ?: @""]
                                     : @"";
    if (![self.artworkIdentity isEqual:identity]) {
        self.artworkIdentity = identity;
        self.artworkGeneration++;
        [self.artworkTask cancel];
        self.artwork = nil;
        [self loadArtwork:state identity:identity];
        force = YES;
    }
    CFTimeInterval now = CACurrentMediaTime();
    SCPlaybackSnapshot *previous = self.lastPublished;
    BOOL structural =
        !previous ||
        (SCPlaybackChangesBetween(previous, state) & ~SCPlaybackChangeProgress & ~SCPlaybackChangeBuffer) ||
        previous.duration != state.duration || previous.playbackRate != state.playbackRate;
    if (!force && !structural && now - self.lastCalibration < 5)
        return;
    self.lastPublished = state;
    self.lastCalibration = now;
    if (!state.track || state.state == SCPlaybackIdle || state.state == SCPlaybackFailed) {
        MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = nil;
        return;
    }
    NSMutableDictionary *info = [NSMutableDictionary new];
    info[MPMediaItemPropertyTitle] = state.track.title ?: @"";
    info[MPMediaItemPropertyArtist] = state.track.artistName ?: state.track.subtitle ?: @"";
    info[MPMediaItemPropertyAlbumTitle] = state.track.albumTitle ?: @"";
    info[MPNowPlayingInfoPropertyMediaType] = @(MPNowPlayingInfoMediaTypeAudio);
    info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = @1;
    info[MPNowPlayingInfoPropertyPlaybackRate] = @(state.playing && !state.seeking ? state.playbackRate : 0);
    if (isfinite(state.duration) && state.duration > 0)
        info[MPMediaItemPropertyPlaybackDuration] = @(state.duration);
    if (isfinite(state.progress) && state.progress >= 0)
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(state.progress);
    info[MPNowPlayingInfoPropertyPlaybackQueueCount] = @(state.queue.count);
    if (state.index < state.queue.count)
        info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = @(state.index);
    if (self.artwork)
        info[MPMediaItemPropertyArtwork] = self.artwork;
    MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = info;
}

- (void)loadArtwork:(SCPlaybackSnapshot *)state identity:(NSString *)identity {
    if (!state.track)
        return;
    UIImage *placeholder = [SCImagePlaceholder artworkPlaceholder];
    [self setArtworkImage:placeholder];
    if (!state.track.artworkURL)
        return;
    NSUInteger generation = self.artworkGeneration;
    __weak typeof(self) weakSelf = self;
    self.artworkTask = [[SCArtworkCache manager]
        loadImageWithURL:state.track.artworkURL
                 options:SDWebImageScaleDownLargeImages
                 context:@{SDWebImageContextImageThumbnailPixelSize : [NSValue valueWithCGSize:CGSizeMake(512, 512)]}
                progress:nil
               completed:^(UIImage *image,
                           NSData *data,
                           NSError *error,
                           SDImageCacheType cacheType,
                           BOOL finished,
                           NSURL *url) {
                   if (!finished || !image)
                       return;
                   dispatch_async(dispatch_get_main_queue(), ^{
                       typeof(self) self = weakSelf;
                       if (!self || !self.started || generation != self.artworkGeneration ||
                           ![self.artworkIdentity isEqual:identity] ||
                           self.manager.snapshot.sessionID != state.sessionID)
                           return;
                       [self setArtworkImage:image];
                       [self render:self.manager.snapshot force:YES];
                   });
               }];
}

- (void)setArtworkImage:(UIImage *)image {
    if (image)
        self.artwork = [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size
                                                       requestHandler:^UIImage *(CGSize size) {
                                                           return image;
                                                       }];
}

@end
