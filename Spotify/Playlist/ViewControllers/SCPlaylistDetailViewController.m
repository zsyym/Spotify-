#import "SCPlaylistDetailViewController.h"
#import "SCLibraryStore.h"
#import "SCPlaybackManager.h"
#import "SCPlaylistDetailModel.h"
#import "SCPlaylistDetailProvider.h"
#import "SCPlaylistDetailView.h"
#import "SCPlaylistHeaderView.h"
#import "SCPlaylistTrackCell.h"

@interface SCPlaylistDetailViewController () <UICollectionViewDataSource, UICollectionViewDelegate>

@property (nonatomic, strong) SCPlaylistDetailProvider *provider;
@property (nonatomic, strong) SCPlaylistDetailModel *model;
@property (nonatomic, strong) SCPlaylistDetailView *detailView;

@end

@implementation SCPlaylistDetailViewController

#pragma mark - Lifecycle

- (instancetype)initWithPlaylist:(SCPlaylist *)playlist {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _model = [[SCPlaylistDetailModel alloc] initWithPlaylist:playlist];
        if (playlist.remote) {
            _provider = [[SCPlaylistDetailProvider alloc] initWithPlaylist:playlist
                                                                   service:[SCNeteaseMusicService new]];
        }
        self.title = playlist.title;
    }
    return self;
}

- (void)loadView {
    self.detailView = [SCPlaylistDetailView new];
    self.view = self.detailView;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSNotificationCenter *notifications = [NSNotificationCenter defaultCenter];
    [notifications addObserver:self
                      selector:@selector(savedItemsChanged:)
                          name:SCLibraryDidChange
                        object:SCLibraryStore.sharedStore];
    [notifications addObserver:self
                      selector:@selector(playbackChanged:)
                          name:SCPlaybackDidChangeNotification
                        object:SCPlaybackManager.sharedManager];

    [self.detailView setPlaylistTitle:self.model.playlist.title];
    self.detailView.collectionView.dataSource = self;
    self.detailView.collectionView.delegate = self;
    if (self.provider) {
        UIRefreshControl *refresh = [UIRefreshControl new];
        refresh.tintColor = UIColor.whiteColor;
        self.detailView.collectionView.refreshControl = refresh;
        [refresh addTarget:self.provider action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
        [self.detailView.statusButton addTarget:self
                                         action:@selector(handleStatus)
                               forControlEvents:UIControlEventTouchUpInside];
        __weak typeof(self) weakSelf = self;
        self.provider.didChange = ^{
            [weakSelf updateRemoteDetail];
        };
        [self.provider refresh];
    }
    [self.detailView.backButton addTarget:self action:@selector(goBack) forControlEvents:UIControlEventTouchUpInside];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    [self.detailView.collectionView reloadData];
    [self refreshPlaybackHighlight];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (!self.parentViewController || self.navigationController.isBeingDismissed) {
        [self.provider cancel];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Actions

- (void)handleStatus {
    if (self.provider.metadataError) {
        [self.provider retryMetadata];
    } else {
        [self.provider loadNextPage];
    }
}

- (void)updateRemoteDetail {
    SCPlaylistDetailProvider *provider = self.provider;
    NSUInteger previous = self.model.tracks.count;
    if (self.model.playlist != provider.playlist) {
        self.model = [[SCPlaylistDetailModel alloc] initWithPlaylist:provider.playlist];
    }
    self.model.tracks = provider.tracks;
    UICollectionView *list = self.detailView.collectionView;
    if (self.model.tracks.count > previous && [list numberOfItemsInSection:0] == previous) {
        NSMutableArray *paths = [NSMutableArray array];
        for (NSUInteger i = previous; i < self.model.tracks.count; i++) {
            [paths addObject:[NSIndexPath indexPathForItem:i inSection:0]];
        }
        [UIView performWithoutAnimation:^{
            [list insertItemsAtIndexPaths:paths];
        }];
    } else if (self.model.tracks.count != previous) {
        [list reloadData];
    }
    self.title = provider.playlist.title;
    [self.detailView setPlaylistTitle:self.title];
    for (SCPlaylistHeaderView *header in [list visibleSupplementaryViewsOfKind:UICollectionElementKindSectionHeader]) {
        [header configureWithModel:self.model
                    shuffleEnabled:[self isShuffleEnabled]
                           playing:[self isPlayingThisPlaylist]];
    }
    NSString *status = nil;
    BOOL loading = NO;
    BOOL actionable = NO;
    if (provider.loadingMetadata || provider.loadingPage) {
        status = provider.loadingMetadata ? @"Loading playlist…" : @"Loading tracks…";
        loading = YES;
    } else if (provider.metadataError || provider.pageError) {
        status = provider.metadataError ? @"Playlist details unavailable · Retry" : @"Tracks unavailable · Retry";
        actionable = YES;
    } else if (!provider.tracks.count) {
        status = @"No tracks available";
    } else if (provider.hasMore) {
        status = @"Load more tracks";
        actionable = YES;
    } else {
        status = @"End of available tracks";
    }
    [self.detailView showStatus:status loading:loading actionable:actionable];
    if (!provider.loadingMetadata && !provider.loadingPage) {
        [list.refreshControl endRefreshing];
    }
}

- (void)savedItemsChanged:(NSNotification *)note {
    NSString *changedID = note.userInfo[@"savedIdentifier"];
    if (changedID && ([changedID isEqual:self.model.playlist.identifier])) {
        [self.detailView.collectionView reloadData];
    }
}

- (void)playbackChanged:(NSNotification *)notification {
    if (!self.viewIfLoaded.window)
        return;
    [self refreshPlaybackHighlight];
}

- (void)goBack {
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)handleAction:(SCPlaylistAction)action fromHeader:(SCPlaylistHeaderView *)header {
    SCPlaylist *playlist = self.model.playlist;
    switch (action) {
        case SCPlaylistActionSave:
            playlist.saved = !playlist.isSaved;
            [header showSaved:playlist.isSaved
                shuffleEnabled:[self isShuffleEnabled]
                       playing:[self isPlayingThisPlaylist]];
            break;
        case SCPlaylistActionShuffle:
            [SCPlaybackManager.sharedManager toggleShuffle];
            [header showSaved:playlist.isSaved
                shuffleEnabled:[self isShuffleEnabled]
                       playing:[self isPlayingThisPlaylist]];
            break;
        case SCPlaylistActionDownload:
            [self showNotice:@"Download" message:@"Offline downloads are not available yet."];
            break;
        case SCPlaylistActionMore:
            [self showNotice:playlist.title message:@"More playlist options are coming later."];
            break;
        case SCPlaylistActionPlay: {
            SCPlaybackManager *manager = SCPlaybackManager.sharedManager;
            if ([manager.sourceIdentifier isEqualToString:[self playbackSourceIdentifier]]) {
                [manager togglePlayback];
                break;
            }
            if (self.model.tracks.count) {
                // 实际播放历史由音频 Playing 确认后统一记录。
            }
            [manager playQueue:self.model.tracks
                       atIndex:0
                        source:[self playbackSourceTitle]
                    identifier:[self playbackSourceIdentifier]];
            break;
        }
    }
}

- (NSString *)playbackSourceIdentifier {
    return [@"playlist:" stringByAppendingString:self.model.playlist.identifier];
}

- (NSString *)playbackSourceTitle {
    SCPlaylist *playlist = self.model.playlist;
    if (self.provider.hasMore ||
        (playlist.trackCount && self.model.tracks.count < playlist.trackCount.unsignedIntegerValue))
        return [playlist.title stringByAppendingFormat:@" · %lu loaded tracks", (unsigned long)self.model.tracks.count];
    return playlist.title;
}

#pragma mark - Delegate / DataSource

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return self.model.tracks.count;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView
                  cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    SCPlaylistTrackCell *cell =
        [collectionView dequeueReusableCellWithReuseIdentifier:NSStringFromClass(SCPlaylistTrackCell.class)
                                                  forIndexPath:indexPath];
    SCTrack *track = self.model.tracks[indexPath.item];
    SCPlaybackSnapshot *snapshot = SCPlaybackManager.sharedManager.snapshot;
    BOOL current = [track.identifier isEqualToString:snapshot.track.identifier];
    [cell configureWithTrack:track current:current playing:snapshot.playing];
    __weak typeof(self) weakSelf = self;
    cell.moreAction = ^(SCTrack *selected) {
        [weakSelf showNotice:selected.title message:@"More track options are coming later."];
    };
    return cell;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)collectionView
           viewForSupplementaryElementOfKind:(NSString *)kind
                                 atIndexPath:(NSIndexPath *)indexPath {
    SCPlaylistHeaderView *header =
        [collectionView dequeueReusableSupplementaryViewOfKind:kind
                                           withReuseIdentifier:NSStringFromClass(SCPlaylistHeaderView.class)
                                                  forIndexPath:indexPath];
    [header updateTopInset:self.detailView.headerTopInset];
    __weak typeof(self) weakSelf = self;
    header.artworkLoaded = ^(UIImage *image, NSString *cacheKey) {
        [weakSelf.detailView updateAmbientColorFromImage:image cacheKey:cacheKey];
    };
    [header configureWithModel:self.model shuffleEnabled:[self isShuffleEnabled] playing:[self isPlayingThisPlaylist]];
    __weak SCPlaylistHeaderView *weakHeader = header;
    header.actionHandler = ^(SCPlaylistAction action) {
        [weakSelf handleAction:action fromHeader:weakHeader];
    };
    return header;
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    [collectionView deselectItemAtIndexPath:indexPath animated:YES];
    SCTrack *track = self.model.tracks[indexPath.item];
    [SCPlaybackManager.sharedManager playQueue:self.model.tracks
                                       atIndex:indexPath.item
                                        source:[self playbackSourceTitle]
                                    identifier:[self playbackSourceIdentifier]];
    if (self.trackSelectionHandler) {
        self.trackSelectionHandler(track);
    }
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    [self.detailView updateNavigationAppearance];
    if (scrollView.contentOffset.y > 0 && (scrollView.dragging || scrollView.decelerating) &&
        scrollView.contentOffset.y + scrollView.bounds.size.height >= scrollView.contentSize.height - 180 &&
        !self.provider.pageError && self.provider.tracks.count) {
        [self.provider loadNextPage];
    }
}

#pragma mark - Private Methods

- (BOOL)isShuffleEnabled {
    return SCPlaybackManager.sharedManager.queueSnapshot.shuffleEnabled;
}

- (BOOL)isPlayingThisPlaylist {
    SCPlaybackManager *manager = SCPlaybackManager.sharedManager;
    return manager.snapshot.playing && [manager.sourceIdentifier isEqualToString:[self playbackSourceIdentifier]];
}

- (void)refreshPlaybackHighlight {
    SCPlaybackSnapshot *snapshot = SCPlaybackManager.sharedManager.snapshot;
    UICollectionView *list = self.detailView.collectionView;
    for (NSIndexPath *path in list.indexPathsForVisibleItems) {
        if (path.item >= (NSInteger)self.model.tracks.count) {
            continue;
        }
        SCPlaylistTrackCell *cell = (SCPlaylistTrackCell *)[list cellForItemAtIndexPath:path];
        if ([cell isKindOfClass:SCPlaylistTrackCell.class]) {
            SCTrack *track = self.model.tracks[path.item];
            BOOL current = [track.identifier isEqualToString:snapshot.track.identifier];
            [cell configureWithTrack:track current:current playing:snapshot.playing];
        }
    }
    for (SCPlaylistHeaderView *header in [list visibleSupplementaryViewsOfKind:UICollectionElementKindSectionHeader]) {
        [header showSaved:self.model.playlist.isSaved
            shuffleEnabled:[self isShuffleEnabled]
                   playing:[self isPlayingThisPlaylist]];
    }
}

- (void)showNotice:(NSString *)title message:(NSString *)message {
    if (self.presentedViewController) {
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
