#import <UIKit/UIKit.h>
#import "SCHomeViewController.h"
#import "SCHomeSectionModel.h"
#import "SCHomeView.h"
#import "SCHomeThreeRowColumnCell.h"
#import "SCPlaylistHeaderView.h"
#import "SCSearchViewController.h"
#import "SCSearchDataProvider.h"
#import "SCSearchView.h"
#import "SCPlaylistDetailViewController.h"
#import "SCPlaylistDetailProvider.h"
#import "SCAlbumDetailViewController.h"
#import "SCArtistDetailViewController.h"
#import "SCCatalogDetailProvider.h"
#import "SCPlaybackManager.h"
#import "SCMiniPlayerView.h"
#import "SCPlayerView.h"
#import "SCPlaybackQueueCell.h"
#import "SCPlaybackQueueViewController.h"
#import "SCLibraryStore.h"
#import "SCLyricsProvider.h"

@interface SCControlledSearchUIProvider : NSObject <SCSearchDataProviding>
@property (nonatomic, strong) NSMutableDictionary<NSString *, id> *replies;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSURLSessionTask *> *tasks;
@end
@implementation SCControlledSearchUIProvider
- (instancetype)init {
    if ((self = [super init])) {
        _replies = [NSMutableDictionary new];
        _tasks = [NSMutableDictionary new];
    }
    return self;
}

- (NSURLSessionTask *)loadQuery:(NSString *)query
                         filter:(NSString *)filter
                         offset:(NSUInteger)offset
                     completion:(void (^)(NSArray<id<SCMusicItem>> *, NSUInteger, NSError *))completion {
    NSString *key = [NSString stringWithFormat:@"%@:%lu", query, (unsigned long)offset];
    self.replies[key] = [completion copy];
    NSURLSessionTask *task =
        [NSURLSession.sharedSession dataTaskWithURL:[NSURL URLWithString:@"https://example.invalid/"]];
    self.tasks[key] = task;
    return task;
}
@end

@interface SCCatalogDetailViewController (SCIntegrationActions)
- (void)play;
- (void)shuffle;
@end
@interface SCPlaylistDetailViewController (SCIntegrationActions)
- (void)handleAction:(SCPlaylistAction)action fromHeader:(SCPlaylistHeaderView *)header;
@end

static BOOL SCWait(BOOL (^condition)(void), NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (end.timeIntervalSinceNow > 0) {
        if (condition())
            return YES;
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return condition();
}
static BOOL SCRealItem(id<SCMusicItem> item) {
    return item.identifier.length && ![item.identifier hasPrefix:@"local-"] && item.artworkName.length == 0;
}
// 独立模拟器检查程序没有 UIApplicationMain；直接执行控件真实注册的 target/action。
// 这验证业务绑定，不冒充屏幕手势测试。
static void SCTriggerControl(UIControl *control, UIControlEvents event) {
    NSCAssert(control.enabled, @"业务操作控件应可用");
    NSUInteger delivered = 0;
    for (id target in control.allTargets)
        for (NSString *action in [control actionsForTarget:target forControlEvent:event]) {
            SEL selector = NSSelectorFromString(action);
            NSInvocation *invocation =
                [NSInvocation invocationWithMethodSignature:[target methodSignatureForSelector:selector]];
            invocation.target = target;
            invocation.selector = selector;
            if (invocation.methodSignature.numberOfArguments > 2) {
                id sender = control;
                [invocation setArgument:&sender atIndex:2];
            }
            [invocation invoke];
            delivered++;
        }
    NSCAssert(delivered > 0, @"控件必须注册真实业务操作");
}

static void SCCheckSearchRaceAndPagination(void) {
    SCControlledSearchUIProvider *provider = [SCControlledSearchUIProvider new];
    SCSearchViewController *controller = [[SCSearchViewController alloc] initWithDataProvider:provider];
    [controller loadViewIfNeeded];
    SCSearchView *view = (SCSearchView *)controller.view;
    view.field.text = @"old-fixture";
    [(id<UITextFieldDelegate>)controller textFieldShouldReturn:view.field];
    view.field.text = @"new-fixture";
    [(id<UITextFieldDelegate>)controller textFieldShouldReturn:view.field];
    NSCAssert(provider.tasks[@"old-fixture:0"].state != NSURLSessionTaskStateSuspended, @"旧查询已取消");
    NSMutableArray *page = [NSMutableArray new];
    for (NSUInteger i = 0; i < 20; i++) {
        SCTrack *track = [SCTrack new];
        track.identifier = [@(1000 + i) stringValue];
        track.title = @"Isolated test fixture";
        [page addObject:track];
    }
    void (^latest)(NSArray *, NSUInteger, NSError *) = provider.replies[@"new-fixture:0"];
    void (^stale)(NSArray *, NSUInteger, NSError *) = provider.replies[@"old-fixture:0"];
    latest(page, 40, nil);
    stale(@[], 0, [NSError errorWithDomain:@"fixture" code:1 userInfo:nil]);
    NSCAssert(SCWait(
                  ^BOOL {
                      return [[controller valueForKey:@"items"] count] == 20;
                  },
                  3),
              @"新查询生效");
    NSCAssert([[controller valueForKey:@"query"] isEqual:@"new-fixture"], @"旧回调不能覆盖新查询");
    SCTriggerControl(view.statusButton, UIControlEventTouchUpInside);
    void (^more)(NSArray *, NSUInteger, NSError *) = provider.replies[@"new-fixture:20"];
    NSCAssert(more, @"真实分页参数语义");
    SCTrack *next = [SCTrack new];
    next.identifier = @"1020";
    next.title = @"Next isolated fixture";
    more(@[ page.lastObject, next ], 40, nil);
    NSCAssert(SCWait(
                  ^BOOL {
                      return [[controller valueForKey:@"offset"] unsignedIntegerValue] == 22;
                  },
                  3),
              @"offset按原始响应条数推进");
    NSCAssert([[controller valueForKey:@"items"] count] == 21, @"展示去重不吞分页位置");
    puts("Search controlled stale-response/cancellation/pagination checks passed.");
}

int main(void) {
    @autoreleasepool {
        SCCheckSearchRaceAndPagination();
        SCHomeViewController *home = [SCHomeViewController new];
        [home loadViewIfNeeded];
        BOOL loaded = SCWait(
            ^BOOL {
                NSArray<SCHomeSectionModel *> *sections = [home valueForKey:@"sections"];
                if (!sections.count)
                    return NO;
                for (SCHomeSectionModel *section in sections)
                    if (section.loading)
                        return NO;
                return YES;
            },
            25);
        if (!loaded) {
            fprintf(stderr, "Home request timed out\n");
            return 2;
        }
        NSArray<SCHomeSectionModel *> *sections = [home valueForKey:@"sections"];
        SCPlaylist *playlist = nil;
        SCAlbum *album = nil;
        SCArtist *artist = nil;
        NSUInteger filled = 0;
        for (SCHomeSectionModel *section in sections) {
            if (section.error) {
                fprintf(stderr, "Home section failed: %s\n", section.title.UTF8String);
                return 3;
            }
            if (section.items.count)
                filled++;
            for (id<SCMusicItem> item in section.items)
                NSCAssert(SCRealItem(item), @"正式首页不能出现模拟条目");
            if (section.kind == SCHomeSectionKindPlaylists && !playlist)
                playlist = (SCPlaylist *)section.items.firstObject;
            if (section.kind == SCHomeSectionKindAlbums)
                album = (SCAlbum *)section.items.firstObject;
            if (section.kind == SCHomeSectionKindArtists)
                artist = (SCArtist *)section.items.firstObject;
        }
        NSCAssert(playlist && album && artist && filled >= 5, @"真实首页区块完整");
        [((SCHomeView *)home.view).collectionView.refreshControl
            sendActionsForControlEvents:UIControlEventValueChanged];
        NSCAssert(SCWait(
                      ^BOOL {
                          return [[home valueForKey:@"recommendationState"] unsignedIntegerValue] == 2;
                      },
                      25),
                  @"真实首页下拉刷新完成");
        sections = [home valueForKey:@"sections"];
        playlist = nil;
        album = nil;
        artist = nil;
        for (SCHomeSectionModel *section in sections) {
            if (section.kind == SCHomeSectionKindPlaylists && !playlist)
                playlist = (SCPlaylist *)section.items.firstObject;
            if (section.kind == SCHomeSectionKindAlbums)
                album = (SCAlbum *)section.items.firstObject;
            if (section.kind == SCHomeSectionKindArtists)
                artist = (SCArtist *)section.items.firstObject;
            if ([section.title hasPrefix:@"Popular Songs"])
                printf("Live popular songs passed; count=%lu\n", (unsigned long)section.items.count);
        }
        NSCAssert(playlist && album && artist, @"刷新后仍使用当前真实卡片身份");
        puts("Home live pull-to-refresh passed");
        printf("Home live sections passed; playlist=%s album=%s artist=%s\n",
               playlist.identifier.UTF8String,
               album.identifier.UTF8String,
               artist.identifier.UTF8String);

        SCPlaylistDetailViewController *playlistPage =
            [[SCPlaylistDetailViewController alloc] initWithPlaylist:playlist];
        [playlistPage loadViewIfNeeded];
        SCPlaylistDetailProvider *playlistProvider = [playlistPage valueForKey:@"provider"];
        if (!SCWait(
                ^BOOL {
                    return !playlistProvider.loadingMetadata && !playlistProvider.loadingPage;
                },
                25) ||
            playlistProvider.metadataError || playlistProvider.pageError || !playlistProvider.tracks.count) {
            fprintf(stderr, "Live playlist failed\n");
            return 4;
        }
        NSCAssert([playlistProvider.playlist.identifier isEqual:playlist.identifier], @"歌单身份一致");
        for (SCTrack *track in playlistProvider.tracks)
            NSCAssert(SCRealItem(track), @"真实歌单条目");
        printf("Playlist live metadata/page passed; loaded=%lu\n", (unsigned long)playlistProvider.tracks.count);

        SCAlbumDetailViewController *albumPage = [[SCAlbumDetailViewController alloc] initWithAlbum:album];
        [albumPage loadViewIfNeeded];
        SCCatalogDetailProvider *albumProvider = [albumPage valueForKey:@"provider"];
        if (!SCWait(
                ^BOOL {
                    return !albumProvider.loading;
                },
                25) ||
            albumProvider.error || !albumProvider.tracks.count) {
            fprintf(stderr, "Live album failed\n");
            return 5;
        }
        NSCAssert([albumProvider.item.identifier isEqual:album.identifier], @"专辑路由身份一致");
        printf("Album live detail passed; tracks=%lu\n", (unsigned long)albumProvider.tracks.count);

        SCArtistDetailViewController *artistPage = [[SCArtistDetailViewController alloc] initWithArtist:artist];
        [artistPage loadViewIfNeeded];
        SCCatalogDetailProvider *artistProvider = [artistPage valueForKey:@"provider"];
        if (!SCWait(
                ^BOOL {
                    return !artistProvider.loading;
                },
                25) ||
            artistProvider.error || !artistProvider.tracks.count || !artistProvider.albums.count) {
            fprintf(stderr, "Live artist failed\n");
            return 6;
        }
        NSCAssert([artistProvider.item.identifier isEqual:artist.identifier], @"歌手路由身份一致");
        printf("Artist live metadata/hot tracks/albums passed; tracks=%lu albums=%lu\n",
               (unsigned long)artistProvider.tracks.count,
               (unsigned long)artistProvider.albums.count);

        SCPlaybackManager *entryManager = SCPlaybackManager.sharedManager;
        for (NSUInteger i = 0; i < sections.count; i++) {
            SCHomeSectionModel *section = sections[i];
            if (section.kind == SCHomeSectionKindTracks && section.items.count &&
                ![section.title isEqual:@"Recently Played"]) {
                // 让 UICollectionView 自己请求并管理 cell，不能在数据源回调外直接 dequeue。
                home.view.frame = CGRectMake(0, 0, 393, 852);
                [home.view layoutIfNeeded];
                UICollectionView *collection = ((SCHomeView *)home.view).collectionView;
                NSIndexPath *columnPath = [NSIndexPath indexPathForItem:0 inSection:i];
                [collection scrollToItemAtIndexPath:columnPath
                                   atScrollPosition:UICollectionViewScrollPositionTop
                                           animated:NO];
                [collection layoutIfNeeded];
                SCHomeThreeRowColumnCell *column = (id)[collection cellForItemAtIndexPath:columnPath];
                NSCAssert([column isKindOfClass:SCHomeThreeRowColumnCell.class], @"真实首页三行单元格可见");
                UITableView *rows = [column valueForKey:@"tableView"];
                [rows.delegate tableView:rows didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
                NSCAssert([entryManager.snapshot.track.identifier isEqual:section.items[0].identifier],
                          @"首页歌曲入队身份");
                [entryManager pause];
                break;
            }
        }
        [playlistPage handleAction:SCPlaylistActionPlay fromHeader:nil];
        NSCAssert(entryManager.queueSnapshot.originalItems.count == playlistProvider.tracks.count,
                  @"仅将已加载真实歌单条目加入队列");
        NSCAssert([entryManager.sourceIdentifier isEqual:[@"playlist:" stringByAppendingString:playlist.identifier]],
                  @"歌单来源命名空间");
        [entryManager pause];
        [albumPage play];
        NSCAssert(entryManager.queueSnapshot.originalItems.count == albumProvider.tracks.count, @"真实专辑顺序播放");
        NSCAssert([entryManager.sourceIdentifier isEqual:[@"album:" stringByAppendingString:album.identifier]],
                  @"专辑来源命名空间");
        NSString *currentItem = entryManager.queueSnapshot.currentItem.queueItemID;
        if (!entryManager.queueSnapshot.shuffleEnabled)
            [albumPage shuffle];
        NSCAssert(entryManager.queueSnapshot.shuffleEnabled &&
                      [entryManager.queueSnapshot.currentItem.queueItemID isEqual:currentItem],
                  @"专辑随机不替换当前身份");
        [entryManager pause];
        puts("Home/playlist/album entry identity and album shuffle checks passed.");

        SCSearchViewController *search = [SCSearchViewController new];
        [search loadViewIfNeeded];
        SCSearchView *searchView = (SCSearchView *)search.view;
        searchView.field.text = @"海阔天空";
        [(id<UITextFieldDelegate>)search textFieldShouldReturn:searchView.field];
        if (!SCWait(
                ^BOOL {
                    return [[search valueForKey:@"items"] count] > 0;
                },
                25)) {
            fprintf(stderr, "Live search failed\n");
            return 7;
        }
        NSArray<SCTrack *> *results = [search valueForKey:@"items"];
        SCTrack *track = results.firstObject;
        NSCAssert(SCRealItem(track) && track.artworkURL, @"真实搜索与图片地址");
        printf("Search live songs passed; first=%s\n", track.identifier.UTF8String);
        [(id<UICollectionViewDelegate>)search collectionView:searchView.collection
                                    didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
        SCPlaybackManager *manager = SCPlaybackManager.sharedManager;
        NSCAssert([manager.snapshot.track.identifier isEqual:track.identifier], @"点击身份等于队列与当前歌曲");
        NSCAssert([manager.snapshot.track.artworkURL isEqual:track.artworkURL], @"当前封面等于真实歌曲封面");
        BOOL started = SCWait(
            ^BOOL {
                return manager.snapshot.state == SCPlaybackPlaying || manager.snapshot.state == SCPlaybackFailed;
            },
            25);
        if (!started || manager.snapshot.state != SCPlaybackPlaying) {
            fprintf(stderr, "Selected live song did not play; issue=%lu\n", (unsigned long)manager.snapshot.issue);
            return 8;
        }
        if (!SCWait(
                ^BOOL {
                    return manager.snapshot.progress > 0.2;
                },
                8)) {
            fprintf(stderr, "Live media clock did not advance\n");
            return 9;
        }
        SCMiniPlayerView *mini = [SCMiniPlayerView new];
        [mini render:manager.snapshot];
        SCPlayerView *player = [SCPlayerView new];
        [player render:manager.snapshot];
        SCPlaybackQueueCell *cell = [[SCPlaybackQueueCell alloc] initWithStyle:UITableViewCellStyleDefault
                                                               reuseIdentifier:@"live"];
        [cell configureWithTrack:manager.snapshot.track current:YES];
        SCPlaybackQueueViewController *queue = [[SCPlaybackQueueViewController alloc] initWithPlaybackManager:manager];
        [queue loadViewIfNeeded];
        printf("Live selected song/queue/snapshot/render/media clock passed; progress=%.2f\n",
               manager.snapshot.progress);
        [manager pause];
        NSArray *recent = [SCLibraryStore.sharedStore recentItemsForKind:@"track"];
        NSCAssert([[[recent firstObject] identifier] isEqual:track.identifier], @"实际播放记录与当前歌曲一致");
        [SCLibraryStore.sharedStore setSaved:YES item:track];
        NSCAssert([SCLibraryStore.sharedStore containsItem:track], @"真实歌曲可收藏");
        [SCLibraryStore.sharedStore setSaved:NO item:track];
        printf("Actual-play history and local real-item favorite passed\n");
        __block BOOL lyricDone = NO;
        [SCLyricsProvider loadTrack:manager.snapshot.track
                         completion:^(SCLyricsModel *lyrics) {
                             NSCAssert([lyrics.trackID isEqual:track.identifier], @"真实歌词身份一致");
                             printf("Live lyrics returned kind=%lu lines=%lu\n",
                                    (unsigned long)lyrics.kind,
                                    (unsigned long)lyrics.lines.count);
                             lyricDone = YES;
                         }];
        if (!SCWait(
                ^BOOL {
                    return lyricDone;
                },
                20))
            return 10;
        searchView.field.text = @"Beyond";
        SCTriggerControl(searchView.field, UIControlEventEditingChanged);
        NSCAssert(SCWait(
                      ^BOOL {
                          return searchView.trendingButton.menu.children.count > 0 &&
                                 searchView.suggestionsButton.menu.children.count > 0;
                      },
                      25),
                  @"真实热门搜索和搜索建议");
        puts("Live trending and search suggestions passed.");
        for (NSString *filter in @[ @"Albums", @"Artists", @"Playlists" ]) {
            searchView.filterAction(filter);
            NSCAssert(SCWait(
                          ^BOOL {
                              return [[search valueForKey:@"items"] count] > 0;
                          },
                          25),
                      @"真实分类搜索返回内容");
            NSArray *items = [search valueForKey:@"items"];
            for (id item in items)
                NSCAssert(SCRealItem(item), @"真实搜索资源身份");
            printf("Live search %s passed; count=%lu\n", filter.UTF8String, (unsigned long)items.count);
            if ([[search valueForKey:@"hasMore"] boolValue]) {
                NSUInteger oldOffset = [[search valueForKey:@"offset"] unsignedIntegerValue];
                SCTriggerControl(searchView.statusButton, UIControlEventTouchUpInside);
                NSCAssert(SCWait(
                              ^BOOL {
                                  return [[search valueForKey:@"offset"] unsignedIntegerValue] > oldOffset;
                              },
                              25),
                          @"真实搜索分页推进");
                printf("Live search %s pagination passed.\n", filter.UTF8String);
            }
        }
        [manager stop];
        [playlistProvider cancel];
        [albumProvider cancel];
        [artistProvider cancel];
        puts("Real-data UIKit and AFNetworking integration checks passed.");
    }
    return 0;
}
