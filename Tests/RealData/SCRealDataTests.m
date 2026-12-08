#import <XCTest/XCTest.h>
#import "SCNetworkClient.h"
#import "SCNeteaseMusicService.h"
#import "SCMusicResponseMapper.h"
#import "SCCatalogDetailProvider.h"
#import "SCRemoteHomeProvider.h"
#import "SCLibraryStore.h"
#import "SCPlaybackManager.h"
#import "SCSearchDataProvider.h"

static id SCResponse;
static NSError *SCTransportError;
static NSString *SCLastPath;
static NSDictionary *SCLastParameters;
@implementation SCNetworkClient
+ (NSURLSessionTask *)GET:(NSString *)path
               parameters:(NSDictionary *)parameters
                  success:(SCNetworkSuccessBlock)success
                  failure:(SCNetworkFailureBlock)failure {
    SCLastPath = path;
    SCLastParameters = parameters;
    if (SCTransportError)
        failure(nil, SCTransportError);
    else
        success(nil, SCResponse);
    return nil;
}
@end

@interface SCControlledCatalog : SCNeteaseMusicService
@property (nonatomic, strong) NSMutableDictionary<NSString *, id> *callbacks;
@property (nonatomic, strong) NSMutableArray<NSURLSessionTask *> *controlledTasks;
@property (nonatomic, copy) SCRecommendPlaylistSuccessBlock recommendation;
@property (nonatomic, copy) SCMusicServiceFailureBlock recommendationFailure;
@property (nonatomic, copy) NSString *requestedArtistID;
@end
@implementation SCControlledCatalog
- (instancetype)init {
    if ((self = [super init])) {
        _callbacks = [NSMutableDictionary new];
        _controlledTasks = [NSMutableArray new];
    }
    return self;
}

- (NSURLSessionTask *)task {
    NSURLSessionTask *task =
        [NSURLSession.sharedSession dataTaskWithURL:[NSURL URLWithString:@"https://example.invalid/"]];
    [self.controlledTasks addObject:task];
    return task;
}

- (NSURLSessionTask *)fetchRecommendedPlaylistWithLimit:(NSUInteger)limit
                                                success:(SCRecommendPlaylistSuccessBlock)success
                                                failure:(SCMusicServiceFailureBlock)failure {
    self.recommendation = success;
    self.recommendationFailure = failure;
    return self.task;
}

- (NSURLSessionTask *)fetchHomeKind:(NSString *)kind
                         completion:(void (^)(NSArray<id<SCMusicItem>> *, NSError *))completion {
    self.callbacks[kind] = [completion copy];
    return self.task;
}

- (NSURLSessionTask *)fetchAlbum:(NSString *)identifier completion:(void (^)(SCAlbum *, NSError *))completion {
    self.callbacks[@"album"] = [completion copy];
    return self.task;
}

- (NSURLSessionTask *)fetchArtist:(NSString *)identifier completion:(void (^)(SCArtist *, NSError *))completion {
    self.callbacks[@"artist"] = [completion copy];
    return self.task;
}

- (NSURLSessionTask *)fetchArtistTracks:(NSString *)identifier
                             completion:(void (^)(NSArray<SCTrack *> *, NSError *))completion {
    self.requestedArtistID = identifier;
    self.callbacks[@"tracks"] = [completion copy];
    return self.task;
}

- (NSURLSessionTask *)fetchArtistAlbums:(NSString *)identifier
                                 offset:(NSUInteger)offset
                             completion:(void (^)(NSArray<SCAlbum *> *, BOOL, NSError *))completion {
    self.callbacks[@"artistAlbums"] = [completion copy];
    return self.task;
}
@end

@interface SCDataAudioEngine : NSObject <SCAudioEngine>
@property (nonatomic, weak) id<SCAudioEngineDelegate> delegate;
@property (nonatomic) NSUInteger session;
@end
@implementation SCDataAudioEngine
- (void)prepareURL:(NSURL *)url
        trialStart:(NSTimeInterval)start
     durationLimit:(NSTimeInterval)limit
         startTime:(NSTimeInterval)time
           session:(NSUInteger)session {
    self.session = session;
}

- (void)play {
}

- (void)pause {
}

- (void)stop {
}

- (void)seekTo:(NSTimeInterval)seconds {
}

- (void)seekTo:(NSTimeInterval)seconds completion:(void (^)(BOOL))completion {
    completion(YES);
}
@end

@interface SCRealDataTests : XCTestCase
@property (nonatomic, strong) SCNeteaseMusicService *service;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, copy) NSString *suite;
@end
@implementation SCRealDataTests
- (void)setUp {
    self.service = [SCNeteaseMusicService new];
    SCResponse = nil;
    SCTransportError = nil;
    self.suite = [@"SCRealDataTests." stringByAppendingString:NSUUID.UUID.UUIDString];
    self.defaults = [[NSUserDefaults alloc] initWithSuiteName:self.suite];
}

- (void)tearDown {
    [self.defaults removePersistentDomainForName:self.suite];
}

- (NSDictionary *)sample:(NSString *)name {
    NSString *path = [NSString stringWithFormat:@"docs/api/samples/task-12.5/%@.json", name];
    NSData *data = [NSData dataWithContentsOfFile:path];
    XCTAssertNotNil(data);
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}

- (void)drain {
    XCTestExpectation *drained = [self expectationWithDescription:@"main callbacks"];
    dispatch_async(dispatch_get_main_queue(), ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            [drained fulfill];
        });
    });
    [self waitForExpectations:@[ drained ] timeout:3];
}

- (SCTrack *)track {
    SCTrack *track = [SCTrack new];
    track.identifier = @"347230";
    track.title = @"Real saved track";
    track.subtitle = @"Actual credit";
    track.artworkURL = [NSURL URLWithString:@"https://p1.music.126.net/real.jpg"];
    return track;
}

- (SCAlbum *)album {
    return SCMapAlbum([self sample:@"album"][@"album"]);
}

- (SCArtist *)artist {
    return SCMapArtist([self sample:@"artist"][@"data"][@"artist"]);
}

- (void)testNewsongLegacyNestedMapping {
    SCResponse = [self sample:@"newsong"];
    [self.service fetchHomeKind:@"songs"
                     completion:^(NSArray *items, NSError *error) {
                         XCTAssertNil(error);
                         XCTAssertEqual(items.count, 2u);
                         SCTrack *track = items[0];
                         XCTAssertGreaterThan(track.duration, 0);
                         XCTAssertNotNil(track.artworkURL);
                         XCTAssertTrue(SCValidIdentifier(track.identifier));
                         XCTAssertTrue(SCValidIdentifier(track.albumIdentifier));
                         XCTAssertEqual(track.artworkName.length, 0u);
                         XCTAssertNotNil(track.artist);
                     }];
    XCTAssertEqualObjects(SCLastPath, @"personalized/newsong");
    XCTAssertEqualObjects(SCLastParameters[@"limit"], @6);
    XCTAssertNil(SCLastParameters[@"offset"]);
}

- (void)testModernTrackMapping {
    NSArray *tracks = SCMapTracks([self sample:@"artist-songs"][@"songs"]);
    XCTAssertEqual(tracks.count, 2u);
    XCTAssertGreaterThan([tracks[0] duration], 0);
    XCTAssertNotNil([tracks[0] artworkURL]);
}

- (void)testAlbumIdentityAndMetadata {
    SCResponse = [self sample:@"album"];
    [self.service fetchAlbum:@"18905"
                  completion:^(SCAlbum *album, NSError *error) {
                      XCTAssertNil(error);
                      XCTAssertEqualObjects(album.identifier, @"18905");
                      XCTAssertEqual(album.tracks.count, 2u);
                      XCTAssertNotNil(album.artworkURL);
                      XCTAssertNotNil(album.publishTime);
                      XCTAssertGreaterThan(album.releaseYear, 0);
                      for (SCTrack *track in album.tracks)
                          XCTAssertEqualObjects(track.albumIdentifier, album.identifier);
                  }];
}

- (void)testWrongAlbumIdentityRejected {
    SCResponse = [self sample:@"album"];
    [self.service fetchAlbum:@"1"
                  completion:^(SCAlbum *album, NSError *error) {
                      XCTAssertNil(album);
                      XCTAssertNotNil(error);
                  }];
}

- (void)testArtistAvatarAndBackgroundAreActualFields {
    SCResponse = [self sample:@"artist"];
    [self.service fetchArtist:@"2116"
                   completion:^(SCArtist *artist, NSError *error) {
                       XCTAssertNil(error);
                       XCTAssertEqualObjects(artist.identifier, @"2116");
                       XCTAssertNotNil(artist.artworkURL);
                       XCTAssertNotNil(artist.backgroundURL);
                       XCTAssertGreaterThan(artist.biography.length, 0u);
                       XCTAssertNotNil(artist.musicCount);
                       XCTAssertNotNil(artist.albumCount);
                   }];
}

- (void)testArtistAlbumPaginationParameters {
    SCResponse = [self sample:@"artist-albums"];
    [self.service fetchArtistAlbums:@"2116"
                             offset:20
                         completion:^(NSArray *albums, BOOL more, NSError *error) {
                             XCTAssertNil(error);
                             XCTAssertEqual(albums.count, 2u);
                         }];
    XCTAssertEqualObjects(SCLastPath, @"artist/album");
    XCTAssertEqualObjects(SCLastParameters[@"offset"], @20);
    XCTAssertEqualObjects(SCLastParameters[@"limit"], @20);
}

- (void)testArtistAlbumMalformedMoreRejected {
    NSMutableDictionary *response = [[self sample:@"artist-albums"] mutableCopy];
    response[@"more"] = @"bad";
    SCResponse = response;
    [self.service fetchArtistAlbums:@"2116"
                             offset:0
                         completion:^(NSArray *albums, BOOL more, NSError *error) {
                             XCTAssertNotNil(error);
                             XCTAssertEqual(albums.count, 0u);
                         }];
}

- (void)testHomeAlbumArtistChartMapping {
    for (NSString *kind in @[ @"albums", @"artists", @"charts" ]) {
        SCResponse = [self sample:@{@"albums" : @"newalbums", @"artists" : @"artists", @"charts" : @"toplist"}[kind]];
        [self.service fetchHomeKind:kind
                         completion:^(NSArray *items, NSError *error) {
                             XCTAssertNil(error);
                             XCTAssertEqual(items.count, 2u);
                             for (id<SCMusicItem> item in items) {
                                 XCTAssertTrue(SCValidIdentifier(item.identifier));
                                 XCTAssertNotNil(item.artworkURL);
                                 XCTAssertEqual(item.artworkName.length, 0u);
                             }
                         }];
        if (![kind isEqual:@"artists"])
            XCTAssertEqual(SCLastParameters.count, 0u);
    }
}

- (void)testMissingPicturesRemainMissing {
    SCAlbum *album = SCMapAlbum(@{@"id" : @1, @"name" : @"No picture"});
    XCTAssertNil(album.artworkURL);
    XCTAssertEqual(album.artworkName.length, 0u);
    XCTAssertNil(SCArtworkURL(@"http://example.invalid/a.jpg"));
    XCTAssertEqualObjects(SCArtworkURL(@"http://p1.music.126.net/a.jpg").scheme, @"https");
}

- (void)testInvalidIdentifiersAndBooleanIDsRejected {
    XCTAssertNil(SCMapAlbum(@{@"id" : @YES, @"name" : @"bad"}));
    XCTAssertNil(SCMapArtist(@{@"id" : @0, @"name" : @"bad"}));
    XCTAssertNil(SCMapTracks(@[ @{@"id" : @1, @"name" : @"bad", @"dt" : @(INFINITY)} ]));
}

- (void)testRealHotSearchWords {
    SCResponse = [self sample:@"hot"];
    [self.service fetchSearchWords:nil
                        completion:^(NSArray *words, NSError *error) {
                            XCTAssertNil(error);
                            XCTAssertEqual(words.count, 3u);
                        }];
    XCTAssertEqualObjects(SCLastPath, @"search/hot/detail");
}

- (void)testRealSuggestionsAndMobileParameter {
    SCResponse = [self sample:@"suggest"];
    [self.service fetchSearchWords:@"Beyond"
                        completion:^(NSArray *words, NSError *error) {
                            XCTAssertNil(error);
                            XCTAssertEqual(words.count, 3u);
                        }];
    XCTAssertEqualObjects(SCLastParameters[@"type"], @"mobile");
}

- (void)testSuggestionsEmptyAndMalformedResponses {
    SCResponse = @{@"code" : @200, @"result" : @{}};
    [self.service fetchSearchWords:@"empty"
                        completion:^(NSArray *words, NSError *error) {
                            XCTAssertNil(error);
                            XCTAssertEqual(words.count, 0u);
                        }];
    SCResponse = @{@"code" : @200, @"data" : NSNull.null};
    [self.service fetchSearchWords:nil
                        completion:^(NSArray *words, NSError *error) {
                            XCTAssertNotNil(error);
                        }];
}

- (void)testLyricUnavailableDoesNotUseFixture {
    SCResponse = @{@"code" : @200, @"nolyric" : @YES};
    [self.service fetchLyrics:@"347230"
                   completion:^(NSString *lyrics, NSString *translation, NSError *error) {
                       XCTAssertNil(error);
                       XCTAssertNil(lyrics);
                       XCTAssertNil(translation);
                   }];
    XCTAssertEqualObjects(SCLastPath, @"lyric");
}

- (void)testTransportAndBusinessErrorsPropagate {
    SCTransportError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [self.service fetchAlbum:@"18905"
                  completion:^(SCAlbum *album, NSError *error) {
                      XCTAssertEqual(error, SCTransportError);
                      XCTAssertNil(album);
                  }];
    SCTransportError = nil;
    SCResponse = @{@"code" : @301};
    [self.service fetchHomeKind:@"artists"
                     completion:^(NSArray *items, NSError *error) {
                         XCTAssertNotNil(error);
                         XCTAssertEqual(items.count, 0u);
                     }];
}

- (void)testEmptyHomeCollectionsStayEmpty {
    SCResponse = @{@"code" : @200, @"albums" : @[]};
    [self.service fetchHomeKind:@"albums"
                     completion:^(NSArray *items, NSError *error) {
                         XCTAssertNil(error);
                         XCTAssertEqual(items.count, 0u);
                     }];
}

- (void)testLibraryStartsWithoutSeededFavoritesOrHistory {
    [self.defaults setObject:@{@"local-playlist-0" : @8} forKey:@"SCLibrarySaved.v1"];
    [self.defaults setObject:@{@"local-artist-0" : @8} forKey:@"SCLibraryPlayed.v1"];
    SCLibraryStore *store = [[SCLibraryStore alloc] initWithDefaults:self.defaults];
    XCTAssertEqual([store itemsForFilter:nil query:nil sort:nil].count, 0u);
    XCTAssertEqual([store recentItemsForKind:@"track"].count, 0u);
    XCTAssertNotNil([self.defaults dictionaryForKey:@"SCLibrarySaved.v1"]);
}

- (void)testTypedFavoriteIdentityAvoidsNumericCollision {
    SCLibraryStore *store = [[SCLibraryStore alloc] initWithDefaults:self.defaults];
    SCTrack *track = self.track;
    track.identifier = @"1";
    SCAlbum *album = self.album;
    album.identifier = @"1";
    [store setSaved:YES item:track];
    XCTAssertTrue([store containsItem:track]);
    XCTAssertFalse([store containsItem:album]);
    [store setSaved:YES item:album];
    [store setSaved:NO item:track];
    XCTAssertFalse([store containsItem:track]);
    XCTAssertTrue([store containsItem:album]);
}

- (void)testFavoriteRoundTripKeepsRealArtwork {
    SCLibraryStore *store = [[SCLibraryStore alloc] initWithDefaults:self.defaults];
    [store setSaved:YES item:self.track];
    SCLibraryStore *restored = [[SCLibraryStore alloc] initWithDefaults:self.defaults];
    NSArray<SCLibraryItemModel *> *rows = [restored itemsForFilter:@"Songs" query:nil sort:@"Alphabetical"];
    XCTAssertEqual(rows.count, 1u);
    XCTAssertEqualObjects(rows.firstObject.item.artworkURL, self.track.artworkURL);
    XCTAssertEqual([restored itemsForFilter:@"Downloaded" query:nil sort:nil].count, 0u);
}

- (void)testActualLocalFollowAndRecentRecords {
    SCLibraryStore *store = [[SCLibraryStore alloc] initWithDefaults:self.defaults];
    [store setSaved:YES item:self.artist];
    XCTAssertEqual([store itemsForFilter:@"Artists" query:nil sort:nil].count, 1u);
    [store recordPlayedItem:self.track];
    XCTAssertEqual([store recentItemsForKind:@"track"].count, 1u);
    XCTAssertEqual([store recentItemsForKind:@"album"].count, 0u);
}

- (void)testHistoryPreservesPreviouslyKnownArtistCover {
    SCLibraryStore *store = [[SCLibraryStore alloc] initWithDefaults:self.defaults];
    SCArtist *artist = self.artist;
    [store setSaved:YES item:artist];
    SCArtist *credit = [SCArtist new];
    credit.identifier = artist.identifier;
    credit.name = artist.name;
    [store recordPlayedItem:credit];
    XCTAssertEqualObjects([[store recentItemsForKind:@"artist"].firstObject artworkURL], artist.artworkURL);
}

- (void)testInvalidLocalIDsNeverEnterLibrary {
    SCLibraryStore *store = [[SCLibraryStore alloc] initWithDefaults:self.defaults];
    SCTrack *track = self.track;
    track.identifier = @"local-track-0";
    [store setSaved:YES item:track];
    [store recordPlayedItem:track];
    XCTAssertEqual([store itemsForFilter:nil query:nil sort:nil].count, 0u);
    XCTAssertEqual([store recentItemsForKind:@"track"].count, 0u);
}

- (void)testMalformedStoredRecordDoesNotCrashOrPopulate {
    [self.defaults setObject:@{@"track:1" : @{@"item" : @{@"kind" : @"track", @"id" : @"1", @"title" : @[]}}}
                      forKey:@"SCLibraryRealRecords.v2"];
    SCLibraryStore *store = [[SCLibraryStore alloc] initWithDefaults:self.defaults];
    XCTAssertEqual([store itemsForFilter:nil query:nil sort:nil].count, 0u);
}

- (void)testPlaybackSnapshotFreezesRealAlbumInformation {
    SCTrack *track = self.track;
    track.album = self.album;
    track.albumIdentifier = track.album.identifier;
    track.duration = 200;
    SCPlaybackTrack *frozen = [[SCPlaybackTrack alloc] initWithTrack:track];
    NSString *title = track.album.title;
    track.album.title = @"changed";
    XCTAssertEqualObjects(frozen.albumTitle, title);
    XCTAssertEqual(frozen.duration, 200);
    XCTAssertTrue([frozen.displaySubtitle containsString:title]);
}

- (void)testHomePartialSuccessDoesNotWaitForAllRequests {
    SCControlledCatalog *service = [SCControlledCatalog new];
    SCRemoteHomeProvider *provider = [[SCRemoteHomeProvider alloc] initWithService:service];
    __block NSArray<SCHomeSectionModel *> *snapshot;
    [provider loadSectionsWithCompletion:^(NSArray *sections, NSError *error) {
        XCTAssertNil(error);
        snapshot = sections;
    }];
    [self drain];
    XCTAssertNotNil(snapshot);
    void (^albums)(NSArray *, NSError *) = service.callbacks[@"albums"];
    albums(@[ self.album ], nil);
    [self drain];
    BOOL hasAlbum = NO, othersLoading = NO;
    for (SCHomeSectionModel *section in snapshot) {
        if (section.kind == SCHomeSectionKindAlbums && section.items.count)
            hasAlbum = YES;
        othersLoading |= section.loading;
    }
    XCTAssertTrue(hasAlbum);
    XCTAssertTrue(othersLoading);
    [provider cancelLoading];
}

- (void)testHomePartialFailureHasNoMockFallback {
    SCControlledCatalog *service = [SCControlledCatalog new];
    SCRemoteHomeProvider *provider = [[SCRemoteHomeProvider alloc] initWithService:service];
    __block NSArray<SCHomeSectionModel *> *snapshot;
    [provider loadSectionsWithCompletion:^(NSArray *sections, NSError *error) {
        snapshot = sections;
    }];
    void (^songs)(NSArray *, NSError *) = service.callbacks[@"songs"];
    songs(@[], [NSError errorWithDomain:@"test" code:1 userInfo:nil]);
    [self drain];
    BOOL failed = NO;
    for (SCHomeSectionModel *section in snapshot) {
        if ([section.title isEqual:@"Recommended New Music"]) {
            XCTAssertNotNil(section.error);
            XCTAssertEqual(section.items.count, 0u);
            failed = YES;
        }
    }
    XCTAssertTrue(failed);
    [provider cancelLoading];
}

- (void)testHomeSupersededResponseIgnored {
    SCControlledCatalog *service = [SCControlledCatalog new];
    SCRemoteHomeProvider *provider = [[SCRemoteHomeProvider alloc] initWithService:service];
    __block NSArray *snapshot;
    [provider loadSectionsWithCompletion:^(NSArray *sections, NSError *error) {
        snapshot = sections;
    }];
    void (^old)(NSArray *, NSError *) = service.callbacks[@"albums"];
    [provider loadSectionsWithCompletion:^(NSArray *sections, NSError *error) {
        snapshot = sections;
    }];
    old(@[ self.album ], nil);
    [self drain];
    for (SCHomeSectionModel *section in snapshot)
        if (section.kind == SCHomeSectionKindAlbums)
            XCTAssertEqual(section.items.count, 0u);
    [provider cancelLoading];
}

- (void)testArtistDetailPublishesTracksDespiteMetadataFailure {
    SCControlledCatalog *service = [SCControlledCatalog new];
    SCCatalogDetailProvider *provider = [[SCCatalogDetailProvider alloc] initWithItem:self.artist service:service];
    [provider refresh];
    void (^metadata)(SCArtist *, NSError *) = service.callbacks[@"artist"];
    void (^tracks)(NSArray *, NSError *) = service.callbacks[@"tracks"];
    metadata(nil, [NSError errorWithDomain:@"test" code:1 userInfo:nil]);
    tracks(@[ self.track ], nil);
    [self drain];
    XCTAssertEqual(provider.tracks.count, 1u);
    XCTAssertNotNil(provider.error);
    XCTAssertTrue(provider.loading);
    [provider cancel];
}

- (void)testDetailRefreshRejectsOldAlbumResult {
    SCControlledCatalog *service = [SCControlledCatalog new];
    SCCatalogDetailProvider *provider = [[SCCatalogDetailProvider alloc] initWithItem:self.album service:service];
    [provider refresh];
    void (^old)(SCAlbum *, NSError *) = service.callbacks[@"album"];
    [provider refresh];
    old(self.album, nil);
    [self drain];
    XCTAssertTrue(provider.loading);
    XCTAssertEqual(provider.tracks.count, 0u);
    [provider cancel];
}

- (void)testArtistAlbumMorePreservesPageAndDeduplicates {
    SCControlledCatalog *service = [SCControlledCatalog new];
    SCCatalogDetailProvider *provider = [[SCCatalogDetailProvider alloc] initWithItem:self.artist service:service];
    [provider refresh];
    void (^artist)(SCArtist *, NSError *) = service.callbacks[@"artist"];
    artist(self.artist, nil);
    void (^tracks)(NSArray *, NSError *) = service.callbacks[@"tracks"];
    tracks(@[ self.track ], nil);
    void (^albums)(NSArray *, BOOL, NSError *) = service.callbacks[@"artistAlbums"];
    SCAlbum *album = self.album;
    albums(@[ album ], YES, nil);
    [self drain];
    [provider loadMoreAlbums];
    albums = service.callbacks[@"artistAlbums"];
    albums(@[ album ], NO, nil);
    [self drain];
    XCTAssertEqual(provider.albums.count, 1u);
    XCTAssertFalse(provider.hasMoreAlbums);
    [provider cancel];
}

- (void)testChangingArtistDoesNotInheritAnotherArtistCover {
    SCLibraryStore *store = [[SCLibraryStore alloc] initWithDefaults:self.defaults];
    SCTrack *track = self.track;
    track.artist = self.artist;
    [store setSaved:YES item:track];
    SCArtist *different = [SCArtist new];
    different.identifier = @"2117";
    different.name = @"Different credit";
    track.artist = different;
    [store recordPlayedItem:track];
    SCTrack *restored = (SCTrack *)[store recentItemsForKind:@"track"].firstObject;
    XCTAssertEqualObjects(restored.artist.identifier, @"2117");
    XCTAssertNil(restored.artist.artworkURL);
}

- (void)testFailedSelectionDoesNotCreateListeningHistory {
    NSArray *before = [[SCLibraryStore.sharedStore recentItemsForKind:@"track"] valueForKey:@"identifier"];
    SCTransportError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:self.service
                                                                              engine:[SCDataAudioEngine new]];
    [manager playQueue:@[ self.track ] atIndex:0 source:@"failure fixture"];
    XCTAssertEqual(manager.snapshot.state, SCPlaybackFailed);
    XCTAssertEqualObjects([[SCLibraryStore.sharedStore recentItemsForKind:@"track"] valueForKey:@"identifier"], before);
}

- (void)testHistoryWaitsForActualPlayingAndRecordsOncePerSession {
    SCResponse = @{
        @"code" : @200,
        @"data" :
            @[ @{@"id" : @347230, @"code" : @200, @"url" : @"https://example.invalid/audio", @"level" : @"standard"} ]
    };
    SCDataAudioEngine *engine = [SCDataAudioEngine new];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:self.service engine:engine];
    __block NSUInteger changes = 0;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:SCLibraryDidChange
                                                                  object:SCLibraryStore.sharedStore
                                                                   queue:nil
                                                              usingBlock:^(NSNotification *note) {
                                                                  changes++;
                                                              }];
    [manager playQueue:@[ self.track ] atIndex:0 source:@"playing fixture"];
    XCTAssertEqual(changes, 0u);
    [engine.delegate session:engine.session changedState:SCAudioEnginePlaying error:nil];
    XCTAssertEqual(changes, 1u);
    [engine.delegate session:engine.session changedState:SCAudioEngineBuffering error:nil];
    [engine.delegate session:engine.session changedState:SCAudioEnginePlaying error:nil];
    XCTAssertEqual(changes, 1u);
    [manager pause];
    [engine.delegate session:engine.session changedState:SCAudioEnginePlaying error:nil];
    XCTAssertEqual(changes, 1u);
    [NSNotificationCenter.defaultCenter removeObserver:observer];
}

- (void)testHomePopularSongsDeriveRealArtistIdentity {
    SCControlledCatalog *service = [SCControlledCatalog new];
    SCRemoteHomeProvider *provider = [[SCRemoteHomeProvider alloc] initWithService:service];
    __block NSArray<SCHomeSectionModel *> *snapshot;
    [provider loadSectionsWithCompletion:^(NSArray *sections, NSError *error) {
        snapshot = sections;
    }];
    void (^artists)(NSArray *, NSError *) = service.callbacks[@"artists"];
    SCArtist *artist = self.artist;
    artists(@[ artist ], nil);
    [self drain];
    XCTAssertEqualObjects(service.requestedArtistID, artist.identifier);
    void (^tracks)(NSArray *, NSError *) = service.callbacks[@"tracks"];
    tracks(@[ self.track ], nil);
    [self drain];
    BOOL found = NO;
    for (SCHomeSectionModel *section in snapshot)
        if ([section.title hasPrefix:@"Popular Songs"]) {
            found = YES;
            XCTAssertTrue([section.title containsString:artist.name]);
            XCTAssertEqual(section.items.count, 1u);
            XCTAssertFalse(section.loading);
        }
    XCTAssertTrue(found);
    [provider cancelLoading];
}

- (void)testPopularArtistFailureRetainsOtherSuccessfulSections {
    SCControlledCatalog *service = [SCControlledCatalog new];
    SCRemoteHomeProvider *provider = [[SCRemoteHomeProvider alloc] initWithService:service];
    __block NSArray<SCHomeSectionModel *> *snapshot;
    [provider loadSectionsWithCompletion:^(NSArray *sections, NSError *error) {
        snapshot = sections;
    }];
    void (^artists)(NSArray *, NSError *) = service.callbacks[@"artists"];
    artists(@[], [NSError errorWithDomain:@"test" code:1 userInfo:nil]);
    void (^albums)(NSArray *, NSError *) = service.callbacks[@"albums"];
    albums(@[ self.album ], nil);
    [self drain];
    for (SCHomeSectionModel *section in snapshot) {
        if ([section.title hasPrefix:@"Popular Songs"]) {
            XCTAssertNotNil(section.error);
            XCTAssertFalse(section.loading);
            XCTAssertEqual(section.items.count, 0u);
        }
        if (section.kind == SCHomeSectionKindAlbums)
            XCTAssertEqual(section.items.count, 1u);
    }
    [provider cancelLoading];
}
@end
