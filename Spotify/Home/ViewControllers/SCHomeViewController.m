#import "SCHomeViewController.h"
#import "SCHomeHeaderView.h"
#import "SCHomePlaylistCell.h"
#import "SCHomeSectionHeaderView.h"
#import "SCHomeShortcutCell.h"
#import "SCHomeThreeRowColumnCell.h"
#import "SCHomeView.h"
#import "SCHomeWaterfallCell.h"
#import "SCLibraryStore.h"
#import "SCMusicNavigation.h"
#import "SCPlaybackManager.h"
#import "SCPlaylist.h"
#import "SCPlaylistDetailViewController.h"
#import "SCRemoteHomeProvider.h"
#import "SCRootContainerViewController.h"

typedef NS_ENUM(NSInteger, SCHomeRecommendationState) {
    SCHomeRecommendationIdle,
    SCHomeRecommendationLoading,
    SCHomeRecommendationSuccess,
    SCHomeRecommendationEmpty,
    SCHomeRecommendationError,
    SCHomeRecommendationRefreshing,
};

@interface SCHomeViewController () <UICollectionViewDataSource, UICollectionViewDelegate>

@property (nonatomic, assign) SCHomeRecommendationState recommendationState;
@property (nonatomic, strong) SCHomeView *homeView;
@property (nonatomic, strong) id<SCHomeDataProviding> dataProvider;
@property (nonatomic, copy) NSArray<SCHomeSectionModel *> *sections;

@end

@implementation SCHomeViewController

#pragma mark - Lifecycle

- (instancetype)init {
    return [self initWithDataProvider:[SCRemoteHomeProvider new]];
}

- (instancetype)initWithDataProvider:(id<SCHomeDataProviding>)dataProvider {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _dataProvider = dataProvider;
        _sections = @[];
        self.title = @"Home";
    }
    return self;
}

- (void)loadView {
    self.homeView = [SCHomeView new];
    self.view = self.homeView;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.homeView.collectionView.dataSource = self;
    self.homeView.collectionView.delegate = self;
    __weak typeof(self) weakSelf = self;
    self.homeView.headerView.profileAction = ^{
        [SCRootContainerViewController openSidebarFrom:weakSelf];
    };
    self.sections = @[];
    [self.homeView showSections:self.sections];
    [self.homeView.collectionView.refreshControl addTarget:self
                                                    action:@selector(loadRecommendations)
                                          forControlEvents:UIControlEventValueChanged];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(playbackChanged:)
                                                 name:SCPlaybackDidChangeNotification
                                               object:SCPlaybackManager.sharedManager];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(libraryChanged:)
                                               name:SCLibraryDidChange
                                             object:SCLibraryStore.sharedStore];
    [self loadRecommendations];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if ([_dataProvider respondsToSelector:@selector(cancelLoading)]) {
        [_dataProvider cancelLoading];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    [self refreshVisibleTracks];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

#pragma mark - Actions

- (void)playbackChanged:(NSNotification *)notification {
    if (!self.viewIfLoaded.window)
        return;
    [self refreshVisibleTracks];
}

#pragma mark - Delegate / DataSource

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView {
    return self.sections.count;
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    SCHomeSectionModel *model = self.sections[section];
    if ([self.homeView isThreeRowSectionAtIndex:section]) {
        return (model.items.count + 2) / 3;
    }
    return model.items.count;
}

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView
                           cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    SCHomeSectionModel *section = self.sections[indexPath.section];
    if (section.kind == SCHomeSectionKindShortcuts) {
        SCHomeShortcutCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"shortcut"
                                                                             forIndexPath:indexPath];
        [cell configureWithItem:section.items[indexPath.item]];
        return cell;
    }
    if ([self.homeView isThreeRowSectionAtIndex:indexPath.section]) {
        SCHomeThreeRowColumnCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"threeRow"
                                                                                   forIndexPath:indexPath];
        NSUInteger start = (NSUInteger)indexPath.item * 3;
        NSUInteger length = start < section.items.count ? MIN((NSUInteger)3, section.items.count - start) : 0;
        NSArray<id<SCMusicItem>> *columnItems =
            length > 0 ? [section.items subarrayWithRange:NSMakeRange(start, length)] : @[];
        SCPlaybackSnapshot *snapshot = SCPlaybackManager.sharedManager.snapshot;
        BOOL artistMode = (section.kind == SCHomeSectionKindArtists);
        [cell configureWithItems:columnItems
                      artistMode:artistMode
                  currentTrackID:snapshot.track.identifier
                         playing:snapshot.playing];

        __weak typeof(self) weakSelf = self;
        cell.selectRowAction = ^(NSInteger rowIndex, id<SCMusicItem> selected) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) {
                return;
            }
            if (artistMode) {
                [SCMusicNavigation openItem:selected from:self];
            } else {
                NSUInteger globalIndex = start + (NSUInteger)rowIndex;
                if (globalIndex < section.items.count) {
                    [SCPlaybackManager.sharedManager playQueue:(NSArray<SCTrack *> *)section.items
                                                       atIndex:globalIndex
                                                        source:section.title];
                }
            }
        };
        cell.libraryAction = ^(NSInteger rowIndex, id<SCMusicItem> selected) {
            SCLibraryStore *store = SCLibraryStore.sharedStore;
            BOOL saved = [store containsItem:selected];
            [store setSaved:!saved item:selected];
            [weakSelf refreshVisibleTracks];
        };
        cell.queueAction = ^(NSInteger rowIndex, id<SCMusicItem> selected) {
            if ([(NSObject *)selected isKindOfClass:SCTrack.class]) {
                [SCPlaybackManager.sharedManager addTrack:(SCTrack *)selected playNext:NO];
            }
        };
        cell.moreAction = ^(NSInteger rowIndex, id<SCMusicItem> selected) {
            __strong typeof(weakSelf) self = weakSelf;
            if (self) {
                [SCMusicNavigation showOptionsFor:selected from:self];
            }
        };
        return cell;
    }
    if ([self.homeView isWaterfallSectionAtIndex:indexPath.section]) {
        SCHomeWaterfallCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"waterfall"
                                                                              forIndexPath:indexPath];
        NSString *badge = [section.title isEqualToString:@"Charts"] ? @"榜单" : @"精选";
        [cell configureWithItem:section.items[indexPath.item] badge:badge];
        return cell;
    }

    SCHomePlaylistCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"card" forIndexPath:indexPath];
    [cell configureWithItem:section.items[indexPath.item] album:section.kind == SCHomeSectionKindAlbums featured:NO];
    return cell;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)collectionView
           viewForSupplementaryElementOfKind:(NSString *)kind
                                 atIndexPath:(NSIndexPath *)indexPath {
    SCHomeSectionHeaderView *header = [collectionView dequeueReusableSupplementaryViewOfKind:kind
                                                                         withReuseIdentifier:@"title"
                                                                                forIndexPath:indexPath];
    [self configureHeader:header atIndex:indexPath.section];
    return header;
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    [collectionView deselectItemAtIndexPath:indexPath animated:YES];
    if ([self.homeView isThreeRowSectionAtIndex:indexPath.section]) {
        return;
    }
    SCHomeSectionModel *section = self.sections[indexPath.section];
    if (indexPath.item >= (NSInteger)section.items.count) {
        return;
    }
    id<SCMusicItem> item = section.items[indexPath.item];
    if ([(NSObject *)item isKindOfClass:SCPlaylist.class]) {
        SCPlaylistDetailViewController *detail =
            [[SCPlaylistDetailViewController alloc] initWithPlaylist:(SCPlaylist *)item];
        [self.navigationController pushViewController:detail animated:YES];
        return;
    }
    [SCMusicNavigation openItem:item from:self];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    [self.homeView updateScrollProgress];
}

#pragma mark - Private Methods

- (void)refreshVisibleTracks {
    SCPlaybackSnapshot *snapshot = SCPlaybackManager.sharedManager.snapshot;
    UICollectionView *collection = self.homeView.collectionView;
    for (NSIndexPath *path in collection.indexPathsForVisibleItems) {
        if (path.section >= (NSInteger)self.sections.count) {
            continue;
        }
        if (![self.homeView isThreeRowSectionAtIndex:path.section]) {
            continue;
        }
        SCHomeThreeRowColumnCell *cell = (SCHomeThreeRowColumnCell *)[collection cellForItemAtIndexPath:path];
        if ([cell isKindOfClass:SCHomeThreeRowColumnCell.class]) {
            [cell refreshVisibleRowsWithCurrentTrackID:snapshot.track.identifier playing:snapshot.playing];
        }
    }
}

- (void)libraryChanged:(NSNotification *)notification {
    [self refreshVisibleTracks];
    if ([self.dataProvider respondsToSelector:@selector(refreshLocalHistory)]) {
        [self.dataProvider refreshLocalHistory];
    }
}

- (void)loadRecommendations {
    if (self.recommendationState == SCHomeRecommendationLoading ||
        self.recommendationState == SCHomeRecommendationRefreshing) {
        return;
    }
    self.recommendationState = self.sections.count ? SCHomeRecommendationRefreshing : SCHomeRecommendationLoading;
    __weak typeof(self) weakSelf = self;
    [self.dataProvider loadSectionsWithCompletion:^(NSArray<SCHomeSectionModel *> *sections, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) self = weakSelf;
            if (!self) {
                return;
            }
            if (error) {
                self.recommendationState = SCHomeRecommendationError;
                [self updateRecommendationHeader];
                [self.homeView.collectionView.refreshControl endRefreshing];
                return;
            }
            self.sections = sections.copy;
            BOOL loading = NO;
            for (SCHomeSectionModel *section in sections) {
                loading |= section.loading;
            }
            self.recommendationState = loading ? SCHomeRecommendationLoading : SCHomeRecommendationSuccess;
            if (!loading) {
                [self.homeView.collectionView.refreshControl endRefreshing];
            }
            [self.homeView showSections:sections];
        });
    }];
}

- (void)updateRecommendationHeader {
    if (!self.sections.count) {
        return;
    }
    NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:self.sections.count - 1];
    SCHomeSectionHeaderView *header =
        (id)[self.homeView.collectionView supplementaryViewForElementKind:UICollectionElementKindSectionHeader
                                                              atIndexPath:path];
    [self configureHeader:header atIndex:path.section];
    [self.homeView.collectionView.collectionViewLayout invalidateLayout];
}

- (void)configureHeader:(SCHomeSectionHeaderView *)header atIndex:(NSInteger)index {
    SCHomeSectionModel *section = self.sections[index];
    NSString *message = nil;
    if (section.loading) {
        message = section.items.count ? @"Refreshing…" : @"Loading music…";
    } else if (section.error) {
        message = section.items.count ? @"Couldn’t refresh. Showing previously loaded music."
                                      : @"Couldn’t load this section.";
    } else if (!section.items.count) {
        message = [section.title isEqual:@"Recently Played"] ? @"No listening history yet." : @"No music available.";
    }
    __weak typeof(self) weakSelf = self;
    header.retryAction = ^{
        [weakSelf loadRecommendations];
    };
    [header configureTitle:section.title message:message loading:section.loading allowsRetry:section.error != nil];
}

@end
