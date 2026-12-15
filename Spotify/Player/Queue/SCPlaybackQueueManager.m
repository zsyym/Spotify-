#import "SCPlaybackQueueManager.h"
#import "SCArtist.h"
#import "SCAlbum.h"

@implementation SCPlaybackQueueItem
+ (BOOL)accessInstanceVariablesDirectly {
    return NO;
}

- (instancetype)initWithTrack:(SCPlaybackTrack *)track identifier:(NSString *)identifier priority:(BOOL)priority {
    if ((self = [super init])) {
        _track = track;
        _queueItemID = identifier.copy;
        _priority = priority;
    }
    return self;
}
@end

@interface SCPlaybackQueueSnapshot ()
@property (nonatomic, copy, readwrite) NSArray *originalItems, *orderedItems, *priorityItems, *upcomingItems;
@property (nonatomic, strong, readwrite) SCPlaybackQueueItem *currentItem;
@property (nonatomic, readwrite) BOOL shuffleEnabled, canGoBack;
@property (nonatomic, readwrite) SCRepeatMode repeatMode;
@property (nonatomic, readwrite) NSUInteger version, historyForwardCount;
@end
@implementation SCPlaybackQueueSnapshot
+ (BOOL)accessInstanceVariablesDirectly {
    return NO;
}
@end

@interface SCPlaybackQueueManager ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, SCPlaybackQueueItem *> *items;
@property (nonatomic, strong) NSMutableArray<NSString *> *original, *order, *priority, *history;
@property (nonatomic, copy) NSString *currentID;
@property (nonatomic) NSInteger position, historyPosition;
@property (nonatomic) BOOL shuffleEnabled;
@property (nonatomic) SCRepeatMode repeatMode;
@property (nonatomic) NSUInteger version;
@property (nonatomic, copy) SCQueueRandomSource randomSource;
@property (nonatomic, strong, readwrite) SCPlaybackQueueSnapshot *snapshot;
@end

@implementation SCPlaybackQueueManager

#pragma mark - Lifecycle

- (instancetype)init {
    return [self initWithRandomSource:^NSUInteger(NSUInteger bound) {
        return arc4random_uniform((uint32_t)bound);
    }];
}

- (instancetype)initWithRandomSource:(SCQueueRandomSource)randomSource {
    if ((self = [super init])) {
        _randomSource = [randomSource copy];
        _items = [NSMutableDictionary new];
        _original = [NSMutableArray new];
        _order = [NSMutableArray new];
        _priority = [NSMutableArray new];
        _history = [NSMutableArray new];
        _position = _historyPosition = -1;
        [self rebuildSnapshot];
    }
    return self;
}

#pragma mark - Public Methods

- (void)replaceTracks:(NSArray<SCPlaybackTrack *> *)tracks index:(NSUInteger)index {
    [self.items removeAllObjects];
    [self.original removeAllObjects];
    [self.priority removeAllObjects];
    [self.history removeAllObjects];
    self.historyPosition = -1;
    self.currentID = nil;
    for (SCPlaybackTrack *track in tracks) {
        SCPlaybackQueueItem *item = [[SCPlaybackQueueItem alloc] initWithTrack:track
                                                                    identifier:NSUUID.UUID.UUIDString
                                                                      priority:NO];
        self.items[item.queueItemID] = item;
        [self.original addObject:item.queueItemID];
    }
    self.order = self.original.mutableCopy;
    self.position = -1;
    if (index < self.original.count) {
        self.currentID = self.original[index];
        self.position = index;
        [self.history addObject:self.currentID];
        self.historyPosition = 0;
    }
    if (self.shuffleEnabled)
        [self rebuildOrderKeepingCurrent];
    [self rebuildSnapshot];
}

- (void)setShuffleEnabled:(BOOL)enabled {
    if (_shuffleEnabled == enabled)
        return;
    _shuffleEnabled = enabled;
    [self rebuildOrderKeepingCurrent];
    [self rebuildSnapshot];
}

- (void)setRepeatMode:(SCRepeatMode)mode {
    if (mode > SCRepeatModeOne || _repeatMode == mode)
        return;
    _repeatMode = mode;
    [self rebuildSnapshot];
}

- (SCPlaybackQueueItem *)advanceNaturally:(BOOL)natural {
    if (!self.currentID)
        return nil;
    if (natural && self.repeatMode == SCRepeatModeOne)
        return self.items[self.currentID];
    if (self.historyPosition + 1 < (NSInteger)self.history.count) {
        self.currentID = self.history[++self.historyPosition];
        [self rebuildSnapshot];
        return self.items[self.currentID];
    }
    NSString *next = self.priority.firstObject;
    if (next)
        [self.priority removeObjectAtIndex:0];
    else {
        if (self.position + 1 >= (NSInteger)self.order.count) {
            if (self.repeatMode != SCRepeatModeAll || !self.order.count)
                return nil;
            if (self.shuffleEnabled) {
                [self shuffle:self.order];
                if (self.order.count > 1 && [self.order.firstObject isEqual:self.currentID])
                    [self.order exchangeObjectAtIndex:0 withObjectAtIndex:1];
            }
            self.position = -1;
        }
        next = self.order[++self.position];
    }
    [self visit:next];
    return self.items[next];
}

- (SCPlaybackQueueItem *)previousItem {
    if (self.historyPosition <= 0) {
        NSUInteger index = [self.order indexOfObject:self.currentID ?: @""];
        if (self.shuffleEnabled || index == NSNotFound ||
            (index == 0 && (self.repeatMode != SCRepeatModeAll || self.order.count < 2)))
            return nil;
        NSUInteger previous = index == 0 ? self.order.count - 1 : index - 1;
        [self.history insertObject:self.order[previous] atIndex:0];
        if (self.history.count > 500)
            [self.history removeLastObject];
        self.historyPosition = 1;
    }
    self.currentID = self.history[--self.historyPosition];
    [self rebuildSnapshot];
    return self.items[self.currentID];
}

- (SCPlaybackQueueItem *)selectItemID:(NSString *)identifier {
    if (!self.items[identifier])
        return nil;
    NSUInteger position = [self.order indexOfObject:identifier];
    if (position != NSNotFound)
        self.position = position;
    [self.priority removeObject:identifier];
    [self visit:identifier];
    return self.items[identifier];
}

- (void)appendTrack:(SCPlaybackTrack *)track playNext:(BOOL)playNext {
    SCPlaybackQueueItem *item = [[SCPlaybackQueueItem alloc] initWithTrack:track
                                                                identifier:NSUUID.UUID.UUIDString
                                                                  priority:playNext];
    self.items[item.queueItemID] = item;
    if (playNext)
        [self.priority addObject:item.queueItemID];
    else {
        [self.original addObject:item.queueItemID];
        [self.order addObject:item.queueItemID];
    }
    if (!self.currentID) {
        [self selectItemID:item.queueItemID];
        return;
    }
    [self rebuildSnapshot];
}

- (void)removeItemID:(NSString *)identifier {
    [self removeItemIDs:[NSSet setWithObject:identifier]];
}

- (void)moveUpcomingItemID:(NSString *)identifier beforeItemID:(NSString *)target {
    if ([identifier isEqual:target])
        return;
    // 仅在各自的后续分组内移动，避免拖动隐式改变优先级。
    NSMutableArray *sequence = [self.priority containsObject:identifier] ? self.priority : self.order;
    if (self.snapshot.historyForwardCount || (target && ![sequence containsObject:target]))
        return;
    NSUInteger from = [sequence indexOfObject:identifier],
               to = target ? [sequence indexOfObject:target] : sequence.count;
    if (from == NSNotFound ||
        (sequence == self.order && ((NSInteger)from <= self.position || (NSInteger)to <= self.position)))
        return;
    [sequence removeObjectAtIndex:from];
    if (target)
        [sequence insertObject:identifier atIndex:[sequence indexOfObject:target]];
    else
        [sequence addObject:identifier];
    if (!self.shuffleEnabled && sequence == self.order)
        self.original = self.order.mutableCopy;
    [self rebuildSnapshot];
}

- (void)clearUpcoming {
    [self removeItemIDs:[NSSet setWithArray:[self.snapshot.upcomingItems valueForKey:@"queueItemID"]]];
}

- (NSDictionary *)persistentState {
    NSMutableArray *rows = [NSMutableArray new];
    for (NSString *identifier in [self.items.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        SCPlaybackQueueItem *item = self.items[identifier];
        SCPlaybackTrack *track = item.track;
        [rows addObject:@{
            @"id" : item.queueItemID,
            @"priority" : @(item.priority),
            @"track" : @{
                @"identifier" : track.identifier ?: @"",
                @"duration" : @(isfinite(track.duration) ? MAX(0, track.duration) : 0),
                @"title" : track.title ?: @"",
                @"subtitle" : track.subtitle ?: @"",
                @"artworkName" : track.artworkName ?: @"",
                @"artworkURL" : track.artworkURL.absoluteString ?: @"",
                @"artist" : track.artistName ?: @"",
                @"artistID" : track.artistIdentifier ?: @"",
                @"albumID" : track.albumIdentifier ?: @"",
                @"albumTitle" : track.albumTitle ?: @""
            }
        }];
    }
    return @{
        @"version" : @1,
        @"items" : rows,
        @"original" : self.original.copy,
        @"order" : self.order.copy,
        @"priority" : self.priority.copy,
        @"history" : self.history.copy,
        @"historyPosition" : @(self.historyPosition),
        @"position" : @(self.position),
        @"current" : self.currentID ?: @"",
        @"shuffle" : @(self.shuffleEnabled),
        @"repeat" : @(self.repeatMode)
    };
}

- (BOOL)restoreState:(NSDictionary *)state {
    if (![state isKindOfClass:NSDictionary.class] || ![state[@"version"] isEqual:@1])
        return NO;
    for (NSString *key in @[ @"items", @"original", @"order", @"priority", @"history" ])
        if (![state[key] isKindOfClass:NSArray.class] || [state[key] count] > 100000)
            return NO;
    for (NSString *key in @[ @"position", @"historyPosition", @"shuffle", @"repeat" ])
        if (![state[key] isKindOfClass:NSNumber.class])
            return NO;
    NSMutableDictionary<NSString *, SCPlaybackQueueItem *> *items = [NSMutableDictionary new];
    for (id row in state[@"items"]) {
        if (![row isKindOfClass:NSDictionary.class] || ![row[@"id"] isKindOfClass:NSString.class] ||
            ![row[@"id"] length] || items[row[@"id"]] || ![row[@"track"] isKindOfClass:NSDictionary.class] ||
            ![row[@"priority"] isKindOfClass:NSNumber.class])
            return NO;
        NSDictionary *fields = row[@"track"];
        for (NSString *key in @[
                 @"identifier",
                 @"title",
                 @"subtitle",
                 @"artworkName",
                 @"artworkURL",
                 @"artist",
                 @"artistID",
                 @"albumID"
             ])
            if (![fields[key] isKindOfClass:NSString.class])
                return NO;
        SCTrack *track = [SCTrack new];
        track.identifier = fields[@"identifier"];
        NSNumber *duration = fields[@"duration"];
        if ([duration isKindOfClass:NSNumber.class] && isfinite(duration.doubleValue))
            track.duration = MAX(0, duration.doubleValue);
        track.title = fields[@"title"];
        track.subtitle = fields[@"subtitle"];
        track.artworkName = fields[@"artworkName"];
        track.artworkURL = [fields[@"artworkURL"] length] ? [NSURL URLWithString:fields[@"artworkURL"]] : nil;
        track.albumIdentifier = [fields[@"albumID"] length] ? fields[@"albumID"] : nil;
        if ([fields[@"albumTitle"] isKindOfClass:NSString.class] && [fields[@"albumTitle"] length]) {
            SCAlbum *album = [SCAlbum new];
            album.identifier = track.albumIdentifier ?: @"";
            album.title = fields[@"albumTitle"];
            track.album = album;
        }
        if ([fields[@"artist"] length] || [fields[@"artistID"] length]) {
            SCArtist *artist = [SCArtist new];
            artist.name = fields[@"artist"];
            artist.identifier = fields[@"artistID"];
            track.artist = artist;
        }
        items[row[@"id"]] = [[SCPlaybackQueueItem alloc] initWithTrack:[[SCPlaybackTrack alloc] initWithTrack:track]
                                                            identifier:row[@"id"]
                                                              priority:[row[@"priority"] boolValue]];
    }
    for (NSString *key in @[ @"original", @"order", @"priority", @"history" ])
        for (id identifier in state[key])
            if (![identifier isKindOfClass:NSString.class] || !items[identifier])
                return NO;
    NSSet *original = [NSSet setWithArray:state[@"original"]], *order = [NSSet setWithArray:state[@"order"]];
    NSSet *priority = [NSSet setWithArray:state[@"priority"]];
    if (original.count != [state[@"original"] count] || order.count != [state[@"order"] count] ||
        ![original isEqual:order] || priority.count != [state[@"priority"] count] || [priority intersectsSet:original])
        return NO;
    if ([state[@"history"] count] > 500)
        return NO;
    for (NSString *identifier in original)
        if ([items[identifier] priority])
            return NO;
    for (NSString *identifier in priority)
        if (![items[identifier] priority])
            return NO;
    NSInteger position = [state[@"position"] integerValue], historyPosition = [state[@"historyPosition"] integerValue];
    NSString *current = state[@"current"];
    if (![current isKindOfClass:NSString.class] || position < -1 || position >= (NSInteger)[state[@"order"] count] ||
        historyPosition < -1 || historyPosition >= (NSInteger)[state[@"history"] count] ||
        [state[@"repeat"] unsignedIntegerValue] > SCRepeatModeOne)
        return NO;
    if (items.count &&
        (!items[current] || historyPosition < 0 || ![state[@"history"][historyPosition] isEqual:current]))
        return NO;
    if (!items.count && (current.length || historyPosition != -1 || position != -1))
        return NO;
    self.items = items;
    self.original = [state[@"original"] mutableCopy];
    self.order = [state[@"order"] mutableCopy];
    self.priority = [state[@"priority"] mutableCopy];
    self.history = [state[@"history"] mutableCopy];
    self.position = position;
    self.historyPosition = historyPosition;
    self.currentID = current.length ? current : nil;
    _shuffleEnabled = [state[@"shuffle"] boolValue];
    _repeatMode = [state[@"repeat"] unsignedIntegerValue];
    [self rebuildSnapshot];
    return YES;
}

#pragma mark - Private Methods

- (NSMutableArray<NSString *> *)filteredIdentifiers:(NSArray<NSString *> *)identifiers
                                           removing:(NSSet<NSString *> *)removed {
    NSMutableArray *remaining = [NSMutableArray new];
    for (NSString *identifier in identifiers)
        if (![removed containsObject:identifier])
            [remaining addObject:identifier];
    return remaining;
}

- (void)removeItemIDs:(NSSet<NSString *> *)identifiers {
    NSMutableSet *removed = identifiers.mutableCopy;
    [removed removeObject:self.currentID ?: @""];
    [removed intersectSet:[NSSet setWithArray:self.items.allKeys]];
    if (!removed.count)
        return;
    NSInteger position = self.position, historyPosition = self.historyPosition;
    for (NSInteger i = 0; i <= position; i++)
        if ([removed containsObject:self.order[i]])
            self.position--;
    for (NSInteger i = 0; i <= historyPosition; i++)
        if ([removed containsObject:self.history[i]])
            self.historyPosition--;
    self.original = [self filteredIdentifiers:self.original removing:removed];
    self.order = [self filteredIdentifiers:self.order removing:removed];
    self.priority = [self filteredIdentifiers:self.priority removing:removed];
    self.history = [self filteredIdentifiers:self.history removing:removed];
    [self.items removeObjectsForKeys:removed.allObjects];
    [self rebuildSnapshot];
}

- (void)shuffle:(NSMutableArray *)values {
    for (NSUInteger i = values.count; i > 1; i--) {
        NSUInteger j = self.randomSource(i);
        NSAssert(j < i, @"随机源必须返回 [0, upperBound)");
        [values exchangeObjectAtIndex:i - 1 withObjectAtIndex:j];
    }
}

- (void)rebuildOrderKeepingCurrent {
    NSString *anchor =
        [self.original containsObject:self.currentID]
            ? self.currentID
            : (self.position >= 0 && self.position < (NSInteger)self.order.count ? self.order[self.position] : nil);
    self.order = self.original.mutableCopy;
    if (self.shuffleEnabled) {
        [self.order removeObject:anchor ?: @""];
        [self shuffle:self.order];
        if ([self.original containsObject:anchor])
            [self.order insertObject:anchor atIndex:0];
    }
    // 模式切换视为新的前进路径；历史回退仍保留，旧前进分支不再覆盖新策略。
    if (self.historyPosition + 1 < (NSInteger)self.history.count)
        [self.history
            removeObjectsInRange:NSMakeRange(self.historyPosition + 1, self.history.count - self.historyPosition - 1)];
    NSUInteger index = [self.order indexOfObject:anchor ?: @""];
    self.position = index == NSNotFound ? -1 : (NSInteger)index;
}

- (void)visit:(NSString *)identifier {
    if (self.historyPosition + 1 < (NSInteger)self.history.count)
        [self.history
            removeObjectsInRange:NSMakeRange(self.historyPosition + 1, self.history.count - self.historyPosition - 1)];
    [self.history addObject:identifier];
    if (self.history.count > 500)
        [self.history removeObjectAtIndex:0];
    self.historyPosition = self.history.count - 1;
    self.currentID = identifier;
    [self rebuildSnapshot];
}

- (NSArray *)resolved:(NSArray *)identifiers {
    NSMutableArray *resolved = [NSMutableArray new];
    for (NSString *identifier in identifiers)
        if (self.items[identifier])
            [resolved addObject:self.items[identifier]];
    return resolved.copy;
}

- (void)rebuildSnapshot {
    SCPlaybackQueueSnapshot *snapshot = [SCPlaybackQueueSnapshot new];
    snapshot.originalItems = [self resolved:self.original];
    snapshot.orderedItems = [self resolved:self.order];
    snapshot.priorityItems = [self resolved:self.priority];
    snapshot.currentItem = self.items[self.currentID ?: @""];
    snapshot.shuffleEnabled = self.shuffleEnabled;
    snapshot.repeatMode = self.repeatMode;
    NSUInteger currentIndex = [self.order indexOfObject:self.currentID ?: @""];
    snapshot.canGoBack = self.historyPosition > 0 ||
                         (!self.shuffleEnabled && currentIndex != NSNotFound &&
                          (currentIndex > 0 || (self.repeatMode == SCRepeatModeAll && self.order.count > 1)));
    snapshot.version = ++self.version;
    snapshot.historyForwardCount = self.history.count - self.historyPosition - 1;
    NSMutableArray *upcoming = [NSMutableArray new];
    if (self.historyPosition + 1 < (NSInteger)self.history.count)
        [upcoming addObjectsFromArray:[self.history subarrayWithRange:NSMakeRange(self.historyPosition + 1,
                                                                                  self.history.count -
                                                                                      self.historyPosition - 1)]];
    [upcoming addObjectsFromArray:self.priority];
    if (self.position + 1 < (NSInteger)self.order.count)
        [upcoming addObjectsFromArray:[self.order subarrayWithRange:NSMakeRange(self.position + 1,
                                                                                self.order.count - self.position - 1)]];
    snapshot.upcomingItems = [self resolved:upcoming];
    self.snapshot = snapshot;
    // 已消费的优先条目仅保留到历史淘汰；避免无限添加造成泄漏。
    NSMutableSet *retained = [NSMutableSet setWithArray:self.original];
    [retained addObjectsFromArray:self.priority];
    [retained addObjectsFromArray:self.history];
    for (NSString *identifier in self.items.allKeys)
        if (![retained containsObject:identifier])
            [self.items removeObjectForKey:identifier];
}

@end
