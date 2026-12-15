#import "SCPlaybackSnapshot.h"
#import "SCAlbum.h"
#import "SCPlaybackQueueManager.h"

@implementation SCPlaybackTrack

+ (BOOL)accessInstanceVariablesDirectly {
    return NO;
}

- (instancetype)initWithTrack:(SCTrack *)track {
    if ((self = [super init])) {
        _duration = track.duration;
        _identifier = track.identifier.copy;
        _title = track.title.copy;
        _subtitle = track.subtitle.copy;
        _artworkName = track.artworkName.copy;
        _artworkURL = track.artworkURL.copy;
        _artistName = track.artist.name.copy;
        _artistIdentifier = track.artist.identifier.copy;
        _albumIdentifier = track.albumIdentifier.copy;
        _albumTitle = track.album.title.copy;
    }
    return self;
}

- (NSString *)displaySubtitle {
    NSString *artist = self.subtitle.length ? self.subtitle : (self.artistName ?: @"");
    if (!self.albumTitle.length)
        return artist;
    return artist.length ? [artist stringByAppendingFormat:@" · %@", self.albumTitle] : self.albumTitle;
}

@end

@interface SCPlaybackSnapshot ()
@property (nonatomic, assign, readwrite) NSTimeInterval bufferedTime;
@property (nonatomic, readwrite) BOOL lyricsMappingKnown;
@property (nonatomic, readwrite) NSTimeInterval lyricsTimeOffset;
@property (nonatomic, readwrite) double playbackRate;
@end

@implementation SCPlaybackSnapshot

+ (BOOL)accessInstanceVariablesDirectly {
    return NO;
}

#pragma mark - Lifecycle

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
                queueSnapshot:(SCPlaybackQueueSnapshot *)queueSnapshot {
    if ((self = [super init])) {
        _queueSnapshot = queueSnapshot;
        _queue = [queue copy];
        _index = index;
        _track = index < queue.count ? queue[index] : nil;
        _duration = duration;
        _wantsPlayback = wantsPlayback;
        _statusMessage = statusMessage.copy;
        _source = [source copy];
        _state = state;
        _issue = issue;
        _playing = state == SCPlaybackPlaying;
        _version = version;
        _sessionID = session;
        _seeking = seeking;
        _hasResource = resource != nil;
        _actualQuality = resource.actualQuality;
        _access = resource.access;
        _bitrate = resource.bitrate.copy;
        _sourceIdentifier = sourceIdentifier.copy;
        _progress = progress;
        _mode = mode;
        _favorite = favorite;
    }
    return self;
}

@end

static BOOL SCEqual(id a, id b) {
    return a == b || [a isEqual:b];
}

SCPlaybackChanges SCPlaybackChangesBetween(SCPlaybackSnapshot *old, SCPlaybackSnapshot *state) {
    if (!old)
        return SCPlaybackChangeAll;
    if (old == state)
        return 0;
    SCPlaybackChanges changes = 0;
    if (old.sessionID != state.sessionID || old.track != state.track)
        changes |= SCPlaybackChangeTrack;
    if (old.state != state.state || old.wantsPlayback != state.wantsPlayback || old.seeking != state.seeking ||
        old.issue != state.issue || old.mode != state.mode || (old.progress > 3) != (state.progress > 3) ||
        !SCEqual(old.statusMessage, state.statusMessage) || !SCEqual(old.source, state.source))
        changes |= SCPlaybackChangeControls;
    if (old.progress != state.progress || old.duration != state.duration ||
        old.lyricsMappingKnown != state.lyricsMappingKnown || old.lyricsTimeOffset != state.lyricsTimeOffset ||
        old.playbackRate != state.playbackRate)
        changes |= SCPlaybackChangeProgress;
    if (old.bufferedTime != state.bufferedTime)
        changes |= SCPlaybackChangeBuffer;
    if (old.queueSnapshot.version != state.queueSnapshot.version)
        changes |= SCPlaybackChangeQueue | SCPlaybackChangeControls;
    if (old.hasResource != state.hasResource || old.actualQuality != state.actualQuality ||
        old.access != state.access || !SCEqual(old.bitrate, state.bitrate))
        changes |= SCPlaybackChangeQuality;
    if (old.favorite != state.favorite)
        changes |= SCPlaybackChangeFavorite;
    return changes;
}
