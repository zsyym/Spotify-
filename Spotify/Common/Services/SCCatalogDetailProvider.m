#import "SCCatalogDetailProvider.h"

@interface SCCatalogDetailProvider ()
@property (nonatomic, strong, readwrite) id<SCMusicItem> item;
@property (nonatomic, copy, readwrite) NSArray<SCTrack *> *tracks;
@property (nonatomic, copy, readwrite) NSArray<SCAlbum *> *albums;
@property (nonatomic, readwrite) BOOL hasMoreAlbums;
@property (nonatomic, strong) id<SCMusicCatalogProviding> service;
@property (nonatomic, strong) NSMutableArray<NSURLSessionTask *> *tasks;
@property (nonatomic, strong) NSMutableSet<NSString *> *pending;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSError *> *errors;
@property (nonatomic) NSUInteger generation, albumOffset;
@end
@implementation SCCatalogDetailProvider

#pragma mark - Lifecycle

- (instancetype)initWithItem:(id<SCMusicItem>)item service:(id<SCMusicCatalogProviding>)service {
    if ((self = [super init])) {
        _item = item;
        _service = service;
        _tracks = [item isKindOfClass:SCAlbum.class] ? [(SCAlbum *)item tracks] : @[];
        _albums = @[];
        _tasks = [NSMutableArray new];
        _pending = [NSMutableSet new];
        _errors = [NSMutableDictionary new];
    }
    return self;
}

- (void)dealloc {
    for (NSURLSessionTask *task in _tasks)
        [task cancel];
}

#pragma mark - Public Methods

- (void)refresh {
    [self cancel];
    [self.errors removeAllObjects];
    self.albumOffset = 0;
    NSUInteger generation = self.generation;
    __weak typeof(self) weakSelf = self;
    if ([self.item isKindOfClass:SCAlbum.class]) {
        [self.pending addObject:@"album"];
        [self publish];
        [self retainTask:[self.service fetchAlbum:self.item.identifier
                                       completion:^(SCAlbum *album, NSError *error) {
                                           [weakSelf deliver:@"album"
                                                  generation:generation
                                                       error:error
                                                      update:^{
                                                          weakSelf.item = album;
                                                          weakSelf.tracks = album.tracks;
                                                      }];
                                       }]];
        return;
    }
    [self.pending addObjectsFromArray:@[ @"artist", @"tracks", @"albums" ]];
    [self publish];
    [self retainTask:[self.service fetchArtist:self.item.identifier
                                    completion:^(SCArtist *artist, NSError *error) {
                                        [weakSelf deliver:@"artist"
                                               generation:generation
                                                    error:error
                                                   update:^{
                                                       weakSelf.item = artist;
                                                   }];
                                    }]];
    [self retainTask:[self.service fetchArtistTracks:self.item.identifier
                                          completion:^(NSArray *tracks, NSError *error) {
                                              [weakSelf deliver:@"tracks"
                                                     generation:generation
                                                          error:error
                                                         update:^{
                                                             weakSelf.tracks = tracks;
                                                         }];
                                          }]];
    [self requestAlbumPage:0 generation:generation];
}

- (void)loadMoreAlbums {
    if (self.loading || !self.hasMoreAlbums)
        return;
    [self.pending addObject:@"albums"];
    [self publish];
    [self requestAlbumPage:self.albumOffset generation:self.generation];
}

- (void)cancel {
    NSAssert(NSThread.isMainThread, @"详情请求必须串行管理");
    self.generation++;
    for (NSURLSessionTask *task in self.tasks)
        [task cancel];
    [self.tasks removeAllObjects];
    [self.pending removeAllObjects];
}

#pragma mark - Private Methods

- (void)retainTask:(NSURLSessionTask *)task {
    if (task)
        [self.tasks addObject:task];
}

- (void)requestAlbumPage:(NSUInteger)offset generation:(NSUInteger)generation {
    __weak typeof(self) weakSelf = self;
    [self retainTask:[self.service fetchArtistAlbums:self.item.identifier
                                              offset:offset
                                          completion:^(NSArray<SCAlbum *> *albums, BOOL more, NSError *error) {
                                              [weakSelf deliver:@"albums"
                                                     generation:generation
                                                          error:error
                                                         update:^{
                                                             typeof(self) self = weakSelf;
                                                             if (!self)
                                                                 return;
                                                             NSMutableArray *merged = offset ? self.albums.mutableCopy
                                                                                             : [NSMutableArray new];
                                                             NSMutableSet *ids = [NSMutableSet
                                                                 setWithArray:[merged valueForKey:@"identifier"]];
                                                             for (SCAlbum *album in albums)
                                                                 if (![ids containsObject:album.identifier]) {
                                                                     [ids addObject:album.identifier];
                                                                     [merged addObject:album];
                                                                 }
                                                             self.albums = merged.copy;
                                                             self.albumOffset = offset + albums.count;
                                                             self.hasMoreAlbums = more && albums.count > 0;
                                                         }];
                                          }]];
}

- (void)deliver:(NSString *)kind
     generation:(NSUInteger)generation
          error:(NSError *)error
         update:(dispatch_block_t)update {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.generation != generation || ![self.pending containsObject:kind])
            return;
        [self.pending removeObject:kind];
        if (error)
            self.errors[kind] = error;
        else {
            [self.errors removeObjectForKey:kind];
            update();
        }
        if (!self.pending.count)
            [self.tasks removeAllObjects];
        [self publish];
    });
}

- (void)publish {
    if (self.didChange)
        self.didChange();
}

#pragma mark - Getters

- (BOOL)loading {
    return self.pending.count > 0;
}

- (NSError *)error {
    return self.errors.allValues.firstObject;
}
@end
