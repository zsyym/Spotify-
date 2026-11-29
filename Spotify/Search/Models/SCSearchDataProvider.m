#import "SCSearchDataProvider.h"
#import "SCNeteaseMusicService.h"

@implementation SCSearchDataProvider

#pragma mark - Public Methods

+ (NSArray<NSString *> *)categories {
    return @[
        @"Pop",
        @"Hip-Hop",
        @"Rock",
        @"Electronic",
        @"Jazz",
        @"Classical",
        @"R&B",
        @"Chill",
        @"Workout",
        @"Indie",
        @"Podcasts",
        @"Focus"
    ];
}

- (void)search:(NSString *)query
      category:(NSString *)category
        filter:(NSString *)filter
    completion:(void (^)(SCSearchResultModel *))completion {
    SCLocalMusicCatalog *catalog = SCLocalMusicCatalog.sharedCatalog;
    // Editorial tags for the local releases and playlists; podcasts have no local episodes.
    NSArray *albumTags = @[
        @"Pop Jazz Chill",
        @"Rock Indie Workout",
        @"Pop R&B",
        @"Classical Focus Chill",
        @"Indie Jazz R&B",
        @"Hip-Hop Electronic Workout"
    ];
    NSArray *playlistTags = @[
        @"Pop Indie",
        @"Hip-Hop Pop",
        @"Indie Rock",
        @"Pop Workout",
        @"Chill Jazz",
        @"Electronic R&B",
        @"Classical Focus",
        @"Indie Hip-Hop",
        @"Jazz R&B",
        @"Electronic Chill",
        @"Rock Workout",
        @"Classical Chill"
    ];
    NSMutableArray *items = [NSMutableArray new];
    for (NSUInteger i = 0; i < catalog.albums.count; i++) {
        if (category.length && ![[albumTags[i] componentsSeparatedByString:@" "] containsObject:category])
            continue;
        SCAlbum *album = catalog.albums[i];
        if ([filter isEqual:@"All"] || [filter isEqual:@"Songs"])
            [items addObjectsFromArray:album.tracks];
        if ([filter isEqual:@"All"] || [filter isEqual:@"Artists"])
            [items addObject:album.artist];
        if ([filter isEqual:@"All"] || [filter isEqual:@"Albums"])
            [items addObject:album];
    }
    if ([filter isEqual:@"All"] || [filter isEqual:@"Playlists"]) {
        for (NSUInteger i = 0; i < catalog.playlists.count; i++) {
            if (!category.length || [[playlistTags[i] componentsSeparatedByString:@" "] containsObject:category])
                [items addObject:catalog.playlists[i]];
        }
    }
    NSString *term = [query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (term.length) {
        [items
            filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id<SCMusicItem> item, NSDictionary *bindings) {
                return [item.title localizedCaseInsensitiveContainsString:term] ||
                       ([(NSObject *)item isKindOfClass:SCTrack.class] &&
                        [((SCTrack *)item).artist.name localizedCaseInsensitiveContainsString:term]) ||
                       ([(NSObject *)item isKindOfClass:SCAlbum.class] &&
                        [((SCAlbum *)item).artist.name localizedCaseInsensitiveContainsString:term]);
            }]];
    }
    completion([[SCSearchResultModel alloc] initWithItems:items]);
}

- (NSURLSessionTask *)loadQuery:(NSString *)query
                         filter:(NSString *)filter
                         offset:(NSUInteger)offset
                     completion:(void (^)(NSArray<id<SCMusicItem>> *, NSUInteger, NSError *))completion {
    [self search:query
          category:nil
            filter:filter
        completion:^(SCSearchResultModel *result) {
            NSUInteger start = MIN(offset, result.items.count);
            completion([result.items subarrayWithRange:NSMakeRange(start, MIN(20, result.items.count - start))],
                       result.items.count,
                       nil);
        }];
    return nil;
}
@end

@implementation SCRemoteSearchProvider
- (NSURLSessionTask *)loadQuery:(NSString *)query
                         filter:(NSString *)filter
                         offset:(NSUInteger)offset
                     completion:(void (^)(NSArray<id<SCMusicItem>> *, NSUInteger, NSError *))completion {
    NSDictionary *types = @{@"Songs" : @1, @"Albums" : @10, @"Artists" : @100, @"Playlists" : @1000};
    return [[SCNeteaseMusicService new] searchKeyword:query
                                                 type:[types[filter] integerValue]
                                               offset:offset
                                                limit:20
                                           completion:completion];
}
@end

@implementation SCSearchHistory
+ (NSArray *)entries {
    return [NSUserDefaults.standardUserDefaults stringArrayForKey:@"SCSearchHistory"] ?: @[];
}
+ (void)confirm:(NSString *)query {
    if (!query.length)
        return;
    NSMutableArray *list = self.entries.mutableCopy;
    [list removeObject:query];
    [list insertObject:query atIndex:0];
    if (list.count > 20)
        [list removeObjectsInRange:NSMakeRange(20, list.count - 20)];
    [NSUserDefaults.standardUserDefaults setObject:list forKey:@"SCSearchHistory"];
}
+ (void)remove:(NSString *)query {
    NSMutableArray *list = self.entries.mutableCopy;
    [list removeObject:query];
    [NSUserDefaults.standardUserDefaults setObject:list forKey:@"SCSearchHistory"];
}
+ (void)clear {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"SCSearchHistory"];
}
@end
