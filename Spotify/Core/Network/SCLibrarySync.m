#import "SCLibrarySync.h"
#import "SCLibraryStore.h"
#import "SCMusicResponseMapper.h"

@interface SCLibrarySync ()
@property (nonatomic, copy) NSArray<NSDictionary *> *playlists;
@property (nonatomic, copy) NSString *syncError;
@property (nonatomic, assign) BOOL active;
@property (nonatomic, assign) BOOL syncing;
@property (nonatomic, assign) BOOL updatingLists;
@property (nonatomic, assign) BOOL reloadLists;
@property (nonatomic, assign) NSUInteger retryDelay;
@property (nonatomic, assign) NSUInteger generation;
@end

@implementation SCLibrarySync

#pragma mark - Lifecycle

+ (instancetype)shared {
    static SCLibrarySync *sync;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sync = [self new];
    });
    return sync;
}

#pragma mark - Public Methods

- (void)start {
    NSString *identifier = SCAccountClient.shared.user[@"id"];
    if (![identifier isKindOfClass:NSString.class] || !identifier.length)
        return;
    NSString *origin = [NSBundle.mainBundle objectForInfoDictionaryKey:@"SCServerBaseURL"];
    NSString *key = [NSString stringWithFormat:@"SCLibrary.v3.%@.%@", origin, identifier];
    [SCLibraryStore.sharedStore selectAccount:key];
    self.active = YES;
    __weak typeof(self) weakSelf = self;
    SCLibraryStore.sharedStore.syncRequested = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf syncChanges];
        });
    };
    [self refresh];
}

- (void)stop {
    self.generation++;
    self.syncing = self.active = self.updatingLists = self.reloadLists = NO;
    self.retryDelay = 0;
    self.playlists = @[];
    self.syncError = nil;
    SCLibraryStore.sharedStore.syncRequested = nil;
    [SCLibraryStore.sharedStore selectAccount:nil];
}

- (void)refresh {
    if (!self.active)
        return;
    [self syncChanges];
    [self refreshPlaylists];
}

- (void)writePlaylist:(NSDictionary *)operation completion:(SCAccountCompletion)completion {
    NSMutableDictionary *op = operation.mutableCopy;
    op[@"op_id"] = NSUUID.UUID.UUIDString;
    [SCAccountClient.shared authorizedRequest:@"v1/me/sync"
                                       method:@"POST"
                                         body:@{@"operations" : @[ op ]}
                                   completion:^(NSDictionary *result, NSString *error) {
                                       [self refreshPlaylists];
                                       completion(result, error);
                                   }];
}

- (void)loadPlaylist:(NSString *)identifier completion:(SCAccountCompletion)completion {
    [self fetchPage:[@"v1/playlists/" stringByAppendingString:identifier]
             cursor:@"0"
              items:[NSMutableArray new]
            version:nil
         completion:completion];
}

- (void)resolveTrackResources:(NSArray<NSString *> *)resources
                   completion:(void (^)(NSDictionary<NSString *, NSString *> *))completion {
    NSMutableArray *identifiers = [NSMutableArray array];
    for (NSString *resource in resources) {
        if ([resource hasPrefix:@"netease:"] && SCValidIdentifier([resource substringFromIndex:8]))
            [identifiers addObject:[resource substringFromIndex:8]];
    }
    [self resolve:identifiers
        completion:^(NSArray *tracks) {
            NSMutableDictionary *titles = [NSMutableDictionary dictionary];
            for (SCTrack *track in tracks) {
                if (track.title.length)
                    titles[[@"netease:" stringByAppendingString:track.identifier]] = track.title;
            }
            completion(titles);
        }];
}

#pragma mark - Private Methods

- (void)syncChanges {
    if (!self.active || self.syncing)
        return;
    self.syncing = YES;
    [self pull];
}

- (void)pull {
    SCLibraryStore *store = SCLibraryStore.sharedStore;
    NSString *path = [@"v1/me/sync?limit=100&cursor=" stringByAppendingString:store.cursor];
    [SCAccountClient.shared
        authorizedRequest:path
                   method:@"GET"
                     body:nil
               completion:^(NSDictionary *result, NSString *error) {
                   NSArray *changes = result[@"changes"];
                   NSString *cursor = result[@"cursor"];
                   if (error || ![changes isKindOfClass:NSArray.class] || ![cursor isKindOfClass:NSString.class] ||
                       (changes.count && [cursor isEqual:store.cursor])) {
                       [self failed:error ?: @"Invalid library response."];
                       return;
                   }
                   if (changes.count)
                       [store applyChanges:changes cursor:cursor];
                   if (changes.count == 100)
                       [self pull];
                   else
                       [self push];
               }];
}

- (void)push {
    SCLibraryStore *store = SCLibraryStore.sharedStore;
    NSArray *pending = store.pendingOperations;
    if (!pending.count) {
        self.syncing = NO;
        self.retryDelay = 0;
        if (self.syncError) {
            self.syncError = nil;
            [self notify];
        }
        [self resolve:store.missingTrackIDs completion:nil];
        return;
    }
    NSArray *batch = [pending subarrayWithRange:NSMakeRange(0, MIN(100, pending.count))];
    [SCAccountClient.shared authorizedRequest:@"v1/me/sync"
                                       method:@"POST"
                                         body:@{@"operations" : batch}
                                   completion:^(NSDictionary *result, NSString *error) {
                                       if (error || [result[@"changes"] count] != batch.count) {
                                           [self failed:error ?: @"Could not confirm changes."];
                                           return;
                                       }
                                       [store acknowledge:batch];
                                       [self pull];
                                   }];
}

- (void)failed:(NSString *)error {
    self.syncing = NO;
    self.syncError = error;
    [self notify];
    self.retryDelay = MIN(120, MAX(5, self.retryDelay * 2));
    NSUInteger generation = self.generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, self.retryDelay * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (generation == self.generation && self.syncError)
            [self refresh];
    });
}

- (void)notify {
    [NSNotificationCenter.defaultCenter postNotificationName:SCLibraryDidChange
                                                      object:SCLibraryStore.sharedStore
                                                    userInfo:@{@"savedIdentifier" : @"*"}];
}

- (void)refreshPlaylists {
    if (!self.active)
        return;
    if (self.updatingLists) {
        self.reloadLists = YES;
        return;
    }
    self.updatingLists = YES;
    [self fetchPage:@"v1/playlists"
             cursor:@"0"
              items:[NSMutableArray new]
            version:nil
         completion:^(NSDictionary *result, NSString *error) {
             self.updatingLists = NO;
             if (!error) {
                 self.playlists = result[@"items"];
                 [self notify];
             }
             if (self.reloadLists) {
                 self.reloadLists = NO;
                 [self refreshPlaylists];
             }
         }];
}

- (void)fetchPage:(NSString *)path
           cursor:(NSString *)cursor
            items:(NSMutableArray *)items
          version:(NSNumber *)version
       completion:(SCAccountCompletion)completion {
    NSString *query = [NSString stringWithFormat:@"%@?limit=100&cursor=%@", path, cursor];
    [SCAccountClient.shared
        authorizedRequest:query
                   method:@"GET"
                     body:nil
               completion:^(NSDictionary *result, NSString *error) {
                   if (error) {
                       completion(nil, error);
                       return;
                   }
                   NSDictionary *playlist = result[@"playlist"];
                   if (version && ![version isEqual:playlist[@"version"]]) {
                       completion(nil, @"The playlist changed. Please reload.");
                       return;
                   }
                   NSArray *page = playlist ? playlist[@"tracks"] : result[@"items"];
                   if ([page isKindOfClass:NSArray.class])
                       [items addObjectsFromArray:page];
                   else
                       page = @[];
                   NSString *next = result[@"cursor"];
                   if (page.count == 100 && next.length && ![cursor isEqual:next]) {
                       [self fetchPage:path cursor:next items:items version:playlist[@"version"] completion:completion];
                   } else if (playlist) {
                       NSMutableArray *ids = [NSMutableArray new];
                       for (NSString *resource in items) {
                           if ([resource hasPrefix:@"netease:"] && SCValidIdentifier([resource substringFromIndex:8]))
                               [ids addObject:[resource substringFromIndex:8]];
                       }
                       [self resolve:ids
                           completion:^(NSArray *tracks) {
                               completion(@{@"playlist" : playlist, @"tracks" : tracks}, nil);
                           }];
                   } else
                       completion(@{@"items" : items}, nil);
               }];
}

- (void)resolve:(NSArray<NSString *> *)ids completion:(void (^)(NSArray *))completion {
    if (!ids.count) {
        if (completion)
            completion(@[]);
        return;
    }
    NSMutableDictionary *tracks = [NSMutableDictionary new];
    NSMutableArray *needed = [NSMutableArray new];
    for (NSString *identifier in ids) {
        SCTrack *track = [SCLibraryStore.sharedStore trackWithID:identifier];
        if (!track || !completion || [track.title hasPrefix:@"Track · "])
            [needed addObject:identifier];
        if (track)
            tracks[identifier] = track;
    }
    [self fetchTracks:needed
               tracks:tracks
                 done:^{
                     if (!completion)
                         return;
                     NSMutableArray *ordered = [NSMutableArray new];
                     for (NSString *identifier in ids) {
                         SCTrack *track = tracks[identifier];
                         if (!track) {
                             track = [SCTrack new];
                             track.identifier = identifier;
                             track.title = [@"Track · " stringByAppendingString:identifier];
                             track.subtitle = @"NetEase";
                         }
                         [ordered addObject:track];
                     }
                     completion(ordered);
                 }];
}

- (void)fetchTracks:(NSMutableArray *)needed tracks:(NSMutableDictionary *)tracks done:(dispatch_block_t)done {
    if (!needed.count) {
        done();
        return;
    }
    NSRange range = NSMakeRange(0, MIN(50, needed.count));
    NSString *ids = [[needed subarrayWithRange:range] componentsJoinedByString:@","];
    [needed removeObjectsInRange:range];
    [SCAccountClient.shared
        authorizedRequest:[@"v1/tracks?ids=" stringByAppendingString:ids]
                   method:@"GET"
                     body:nil
               completion:^(NSDictionary *result, NSString *error) {
                   if (error) {
                       done();
                       return;
                   }
                   NSMutableArray *resolved = [NSMutableArray new];
                   for (NSDictionary *row in result[@"tracks"]) {
                       NSString *identifier = row[@"source_id"];
                       if (![identifier isKindOfClass:NSString.class] || !SCValidIdentifier(identifier))
                           continue;
                       SCTrack *track = [SCTrack new];
                       track.identifier = identifier;
                       track.title = row[@"name"];
                       track.duration = [row[@"duration_ms"] doubleValue] / 1000.0;
                       track.artworkURL = SCArtworkURL(row[@"artwork_url"]);
                       NSArray *artists = row[@"artists"];
                       track.subtitle = [artists isKindOfClass:NSArray.class]
                                            ? [[artists valueForKey:@"name"] componentsJoinedByString:@", "]
                                            : @"";
                       track.albumIdentifier = row[@"album"][@"id"];
                       tracks[identifier] = track;
                       [resolved addObject:track];
                   }
                   if (resolved.count)
                       [SCLibraryStore.sharedStore updateTracks:resolved];
                   [self fetchTracks:needed tracks:tracks done:done];
               }];
}
@end
