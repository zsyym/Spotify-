#import "SCRemoteHomeProvider.h"
#import "SCNeteaseMusicService.h"
#import "SCLibraryStore.h"

@interface SCRemoteHomeProvider ()
@property (nonatomic, strong) id<SCRecommendedPlaylistProviding> service;
@property (nonatomic, strong) NSMutableArray<NSURLSessionTask *> *tasks;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray *> *items;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSError *> *errors;
@property (nonatomic, strong) NSMutableSet<NSString *> *loading;
@property (nonatomic, assign) NSUInteger generation;
@property (nonatomic, copy) SCHomeSectionsCompletion completion;
@property (nonatomic, copy) NSString *popularArtistName;
@end
@implementation SCRemoteHomeProvider

#pragma mark - Lifecycle

- (instancetype)init {
    return [self initWithService:[SCNeteaseMusicService new]];
}

- (instancetype)initWithService:(id<SCRecommendedPlaylistProviding>)service {
    if ((self = [super init])) {
        _service = service;
        _tasks = [NSMutableArray new];
        _items = [NSMutableDictionary new];
        _errors = [NSMutableDictionary new];
        _loading = [NSMutableSet new];
    }
    return self;
}

- (void)dealloc {
    for (NSURLSessionTask *task in _tasks)
        [task cancel];
}

#pragma mark - Public Methods

- (void)loadSectionsWithCompletion:(SCHomeSectionsCompletion)completion {
    [self cancelLoading];
    self.completion = completion;
    NSArray *kinds = @[ @"playlists", @"songs", @"albums", @"artists", @"charts" ];
    for (NSString *kind in kinds) {
        if ([kind isEqual:@"playlists"] || [self.service respondsToSelector:@selector(fetchHomeKind:completion:)])
            [self.loading addObject:kind];
    }
    if ([self.service respondsToSelector:@selector(fetchArtistTracks:completion:)])
        [self.loading addObject:@"popularTracks"];
    NSUInteger generation = self.generation;
    [self publish];
    for (NSString *kind in kinds) {
        if (![self.loading containsObject:kind])
            continue;
        __weak typeof(self) weakSelf = self;
        void (^deliver)(NSArray *, NSError *) = ^(NSArray *items, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                typeof(self) self = weakSelf;
                if (!self || self.generation != generation || ![self.loading containsObject:kind])
                    return;
                [self.loading removeObject:kind];
                if ([kind isEqual:@"artists"] && [self.loading containsObject:@"popularTracks"]) {
                    if (!error && items.count)
                        [self loadPopularTracksForArtist:items.firstObject generation:generation];
                    else {
                        [self.loading removeObject:@"popularTracks"];
                        if (error)
                            self.errors[@"popularTracks"] = error;
                        else {
                            self.items[@"popularTracks"] = @[];
                            self.popularArtistName = nil;
                            [self.errors removeObjectForKey:@"popularTracks"];
                        }
                    }
                }
                if (!self.loading.count)
                    [self.tasks removeAllObjects];
                if (error)
                    self.errors[kind] = error;
                else {
                    self.items[kind] = items.copy;
                    [self.errors removeObjectForKey:kind];
                }
                [self publish];
            });
        };
        NSURLSessionTask *task;
        if ([kind isEqual:@"playlists"])
            task = [self.service fetchRecommendedPlaylistWithLimit:6
                success:^(NSArray *items) {
                    deliver(items, nil);
                }
                failure:^(NSError *error) {
                    deliver(@[], error);
                }];
        else
            task = [(id<SCMusicCatalogProviding>)self.service fetchHomeKind:kind completion:deliver];
        if (task)
            [self.tasks addObject:task];
    }
}

- (void)cancelLoading {
    NSAssert(NSThread.isMainThread, @"首页请求在主线程串行管理");
    self.generation++;
    for (NSURLSessionTask *task in self.tasks)
        [task cancel];
    [self.tasks removeAllObjects];
    [self.loading removeAllObjects];
    self.completion = nil;
}

- (void)refreshLocalHistory {
    [self publish];
}

#pragma mark - Private Methods

- (void)loadPopularTracksForArtist:(SCArtist *)artist generation:(NSUInteger)generation {
    __weak typeof(self) weakSelf = self;
    NSURLSessionTask *task = [(id<SCMusicCatalogProviding>)self.service
        fetchArtistTracks:artist.identifier
               completion:^(NSArray<SCTrack *> *tracks, NSError *error) {
                   dispatch_async(dispatch_get_main_queue(), ^{
                       typeof(self) self = weakSelf;
                       if (!self || generation != self.generation || ![self.loading containsObject:@"popularTracks"])
                           return;
                       [self.loading removeObject:@"popularTracks"];
                       if (error)
                           self.errors[@"popularTracks"] = error;
                       else {
                           self.items[@"popularTracks"] =
                               tracks.count > 6 ? [tracks subarrayWithRange:NSMakeRange(0, 6)] : tracks.copy;
                           self.popularArtistName = artist.name;
                           [self.errors removeObjectForKey:@"popularTracks"];
                       }
                       if (!self.loading.count)
                           [self.tasks removeAllObjects];
                       [self publish];
                   });
               }];
    if (task)
        [self.tasks addObject:task];
}

- (void)publish {
    if (!self.completion)
        return;
    NSArray *kinds = @[ @"playlists", @"songs", @"popularTracks", @"albums", @"artists", @"charts" ];
    NSArray *titles = @[
        @"Public Recommendations",
        @"Recommended New Music",
        self.popularArtistName.length ? [@"Popular Songs · " stringByAppendingString:self.popularArtistName]
                                      : @"Popular Songs",
        @"New Albums",
        @"Popular Artists",
        @"Charts"
    ];
    NSArray *types = @[
        @(SCHomeSectionKindPlaylists),
        @(SCHomeSectionKindTracks),
        @(SCHomeSectionKindTracks),
        @(SCHomeSectionKindAlbums),
        @(SCHomeSectionKindArtists),
        @(SCHomeSectionKindPlaylists)
    ];
    NSMutableArray *sections = [NSMutableArray new];
    NSArray *playlists = self.items[@"playlists"] ?: @[];
    if (playlists.count)
        [sections addObject:[[SCHomeSectionModel alloc] initWithTitle:@""
                                                                 kind:SCHomeSectionKindShortcuts
                                                                items:playlists]];
    for (NSUInteger i = 0; i < kinds.count; i++) {
        NSString *kind = kinds[i];
        [sections addObject:[[SCHomeSectionModel alloc] initWithTitle:titles[i]
                                                                 kind:[types[i] integerValue]
                                                                items:self.items[kind] ?: @[]
                                                              loading:[self.loading containsObject:kind]
                                                                error:self.errors[kind]]];
    }
    NSArray *recent = [SCLibraryStore.sharedStore recentItemsForKind:@"track"];
    if (recent.count > 6)
        recent = [recent subarrayWithRange:NSMakeRange(0, 6)];
    [sections addObject:[[SCHomeSectionModel alloc] initWithTitle:@"Recently Played"
                                                             kind:SCHomeSectionKindTracks
                                                            items:recent]];
    SCHomeSectionsCompletion completion = self.completion;
    NSUInteger generation = self.generation;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        typeof(self) self = weakSelf;
        if (self && generation == self.generation && self.completion == completion)
            completion(sections.copy, nil);
    });
}
@end
