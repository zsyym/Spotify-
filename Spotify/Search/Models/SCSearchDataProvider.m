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

- (NSURLSessionTask *)loadQuery:(NSString *)query
                         filter:(NSString *)filter
                         offset:(NSUInteger)offset
                     completion:(void (^)(NSArray<id<SCMusicItem>> *, NSUInteger, NSError *))completion {
    return [[SCRemoteSearchProvider new] loadQuery:query filter:filter offset:offset completion:completion];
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

- (NSURLSessionTask *)loadSearchWords:(NSString *)query
                           completion:(void (^)(NSArray<NSString *> *, NSError *))completion {
    return [[SCNeteaseMusicService new] fetchSearchWords:query completion:completion];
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
