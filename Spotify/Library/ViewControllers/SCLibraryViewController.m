#import "SCCloudPlaylistViewController.h"
#import "SCLibrarySync.h"
#import "SCLibraryViewController.h"
#import "SCLibraryItemCell.h"
#import "SCLibraryOptionsViewController.h"
#import "SCLibraryStore.h"
#import "SCLibraryView.h"
#import "SCMusicNavigation.h"
#import "SCPlaybackManager.h"
#import "SCRootContainerViewController.h"

@interface SCLibraryViewController () <UICollectionViewDelegateFlowLayout,
                                       UICollectionViewDataSource,
                                       UITextFieldDelegate>

@property (nonatomic, strong) SCLibraryView *page;
@property (nonatomic, copy) NSArray<SCLibraryItemModel *> *items;
@property (nonatomic, copy) NSString *filter;
@property (nonatomic, copy) NSString *sort;
@property (nonatomic, assign) BOOL grid;

@end

@implementation SCLibraryViewController

#pragma mark - Lifecycle

- (void)loadView {
    self.page = [SCLibraryView new];
    self.view = self.page;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self.page.avatar addTarget:self action:@selector(openSidebar) forControlEvents:UIControlEventTouchUpInside];
    self.sort = @"Recently Added";
    [self.page.collection registerClass:SCLibraryItemCell.class forCellWithReuseIdentifier:@"item"];
    self.page.collection.delegate = self;
    self.page.collection.dataSource = self;
    self.page.field.delegate = self;
    [self.page.field addTarget:self action:@selector(refresh) forControlEvents:UIControlEventEditingChanged];
    [self.page.cancelButton addTarget:self action:@selector(closeSearch) forControlEvents:UIControlEventTouchUpInside];
    [self.page.searchButton addTarget:self action:@selector(toggleSearch) forControlEvents:UIControlEventTouchUpInside];
    [self.page.addButton addTarget:self action:@selector(addItem) forControlEvents:UIControlEventTouchUpInside];
    [self.page.sortButton addTarget:self action:@selector(changeSort) forControlEvents:UIControlEventTouchUpInside];
    [self.page.layoutButton addTarget:self action:@selector(changeLayout) forControlEvents:UIControlEventTouchUpInside];
    __weak typeof(self) weakSelf = self;
    self.page.filterAction = ^(NSString *filter) {
        weakSelf.filter = [weakSelf.filter isEqual:filter] ? nil : filter;
        [weakSelf refresh];
    };
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(libraryChanged:)
                                                 name:SCLibraryDidChange
                                               object:SCLibraryStore.sharedStore];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(playbackChanged:)
                                               name:SCPlaybackDidChangeNotification
                                             object:SCPlaybackManager.sharedManager];
    [self refresh];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [SCLibrarySync.shared refresh];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    [self refresh];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Actions

- (void)openSidebar {
    [SCAnimation impactLight];
    [SCRootContainerViewController openSidebarFrom:self];
}

- (void)libraryChanged:(NSNotification *)notification {
    if (notification.userInfo[@"savedIdentifier"] || [self.sort isEqual:@"Recently Played"]) {
        [self refresh];
    }
}

- (void)playbackChanged:(NSNotification *)notification {
    if (!self.viewIfLoaded.window)
        return;
    SCPlaybackSnapshot *state = SCPlaybackManager.sharedManager.snapshot;
    for (NSIndexPath *path in self.page.collection.indexPathsForVisibleItems) {
        if (path.item >= self.items.count)
            continue;
        SCLibraryItemCell *cell = (id)[self.page.collection cellForItemAtIndexPath:path];
        SCLibraryItemModel *row = self.items[path.item];
        BOOL current =
            [(NSObject *)row.item isKindOfClass:SCTrack.class] && [row.item.identifier isEqual:state.track.identifier];
        [cell showItem:row.item
                detail:[self isCloud:row.item] ? row.item.subtitle : [SCMusicNavigation descriptionForItem:row.item]
                  grid:self.grid
               current:current
               playing:state.playing];
    }
}

- (void)closeSearch {
    self.page.field.text = @"";
    [self.page.field resignFirstResponder];
    [self.page setSearchFocused:NO];
    self.page.searchRow.hidden = YES;
    [self refresh];
}

- (void)toggleSearch {
    [SCAnimation impactLight];
    if (self.page.searchRow.hidden) {
        self.page.searchRow.hidden = NO;
        [self.page.field becomeFirstResponder];
    } else {
        [self closeSearch];
    }
}

- (void)changeLayout {
    [SCAnimation selectionChanged];
    self.grid = !self.grid;
    [SCIcon setSymbol:(self.grid ? @"list.bullet" : @"square.grid.2x2")
                  onButton:self.page.layoutButton
        accessibilityLabel:(self.grid ? @"Show list" : @"Show grid")animated:YES];
    [SCAnimation crossDissolveView:self.page.collection
                          duration:SCAnimationDurationFast
                           updates:^{
                               [self.page.collection.collectionViewLayout invalidateLayout];
                               [self.page.collection reloadData];
                           }];
}

- (void)changeSort {
    [SCAnimation impactLight];
    __weak typeof(self) weakSelf = self;
    [self showOptions:@"Sort by"
              options:@[ @"Recently Played", @"Recently Added", @"Alphabetical" ]
             selected:self.sort
              handler:^(NSString *option) {
                  weakSelf.sort = option;
                  [weakSelf refresh];
              }];
}

- (void)addItem {
    [SCAnimation impactLight];
    BOOL signedIn = SCAccountClient.shared.user != nil;
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"Create playlist"
                                            message:signedIn ? nil : @"Log in to create a playlist."
                                     preferredStyle:UIAlertControllerStyleAlert];
    if (signedIn) {
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.placeholder = @"Playlist name";
        }];
        UITextField *field = alert.textFields.firstObject;
        [alert addAction:[UIAlertAction
                             actionWithTitle:@"Create"
                                       style:UIAlertActionStyleDefault
                                     handler:^(UIAlertAction *action) {
                                         NSString *title = [field.text
                                             stringByTrimmingCharactersInSet:NSCharacterSet
                                                                                 .whitespaceAndNewlineCharacterSet];
                                         if (!title.length) {
                                             [self showError:@"Enter a playlist name."];
                                             return;
                                         }
                                         [SCLibrarySync.shared writePlaylist:@{@"action" : @"create", @"title" : title}
                                                                  completion:^(NSDictionary *result, NSString *error) {
                                                                      if (error)
                                                                          [self showError:error];
                                                                      else {
                                                                          self.filter = @"Playlists";
                                                                          [self closeSearch];
                                                                      }
                                                                  }];
                                     }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showError:(NSString *)error {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Playlist"
                                                                   message:error
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Delegate / DataSource

- (void)textFieldDidBeginEditing:(UITextField *)field {
    [self.page setSearchFocused:YES];
}

- (void)textFieldDidEndEditing:(UITextField *)field {
    [self.page setSearchFocused:NO];
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [field resignFirstResponder];
    return YES;
}

- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section {
    return self.items.count;
}

- (CGSize)collectionView:(UICollectionView *)view
                    layout:(UICollectionViewLayout *)layout
    sizeForItemAtIndexPath:(NSIndexPath *)path {
    CGFloat width = CGRectGetWidth(view.bounds);
    CGFloat tile = floor((width - SCSpacingSM) / 2);
    return self.grid ? CGSizeMake(tile, tile + 54) : CGSizeMake(width, 66);
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    SCLibraryItemCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"item" forIndexPath:path];
    SCLibraryItemModel *row = self.items[path.item];
    NSString *detail = [self isCloud:row.item] ? row.item.subtitle : [SCMusicNavigation descriptionForItem:row.item];
    if (row.downloaded) {
        detail = [detail stringByAppendingString:@" · Local"];
    }
    SCPlaybackSnapshot *state = SCPlaybackManager.sharedManager.snapshot;
    BOOL current =
        [(NSObject *)row.item isKindOfClass:SCTrack.class] && [row.item.identifier isEqual:state.track.identifier];
    [cell showItem:row.item detail:detail grid:self.grid current:current playing:state.playing];
    __weak typeof(self) weakSelf = self;
    cell.moreAction = ^(id<SCMusicItem> selected) {
        if ([weakSelf isCloud:selected])
            [weakSelf openCloud:selected];
        else
            [SCMusicNavigation showOptionsFor:selected from:weakSelf];
    };
    return cell;
}

- (void)collectionView:(UICollectionView *)view didSelectItemAtIndexPath:(NSIndexPath *)path {
    [self.page.field resignFirstResponder];
    id<SCMusicItem> item = self.items[path.item].item;
    if ([self isCloud:item])
        [self openCloud:item];
    else
        [SCMusicNavigation openItem:item from:self];
}

#pragma mark - Private Methods

- (BOOL)isCloud:(id<SCMusicItem>)item {
    return [item.identifier hasPrefix:@"server:"];
}

- (void)openCloud:(id<SCMusicItem>)item {
    SCCloudPlaylistViewController *detail =
        [[SCCloudPlaylistViewController alloc] initWithIdentifier:[item.identifier substringFromIndex:7]
                                                            title:item.title];
    [self.navigationController pushViewController:detail animated:YES];
}

- (void)refresh {
    self.items = [SCLibraryStore.sharedStore itemsForFilter:self.filter query:self.page.field.text sort:self.sort];
    if (!self.filter.length || [self.filter isEqual:@"Playlists"]) {
        NSMutableArray *rows = [NSMutableArray new];
        for (NSDictionary *list in SCLibrarySync.shared.playlists.reverseObjectEnumerator) {
            SCPlaylist *playlist = [SCPlaylist new];
            playlist.identifier = [@"server:" stringByAppendingString:list[@"id"]];
            playlist.title = list[@"title"];
            playlist.subtitle =
                [list[@"user_id"] isEqual:SCAccountClient.shared.user[@"id"]] ? @"Your playlist" : @"Shared playlist";
            if (self.page.field.text.length &&
                ![playlist.title localizedCaseInsensitiveContainsString:self.page.field.text])
                continue;
            SCLibraryItemModel *row = [SCLibraryItemModel new];
            row.item = playlist;
            [rows addObject:row];
        }
        [rows addObjectsFromArray:self.items];
        if ([self.sort isEqual:@"Alphabetical"])
            [rows sortUsingComparator:^NSComparisonResult(SCLibraryItemModel *a, SCLibraryItemModel *b) {
                return [a.item.title localizedCaseInsensitiveCompare:b.item.title];
            }];
        self.items = rows;
    }
    [self.page selectFilter:self.filter];
    UIButtonConfiguration *sortConfig = self.page.sortButton.configuration;
    sortConfig.title = SCLibrarySync.shared.syncError ? @"Sync pending" : self.sort;
    self.page.sortButton.configuration = sortConfig;
    if (self.items.count) {
        [self.page.stateView clear];
    } else {
        NSString *subtitle = (self.filter.length || self.page.field.text.length)
                                 ? @"Try clearing your search or switching category filter."
                                 : @"Save songs, playlists, albums, or artists to build your library.";
        [self.page.stateView showEmptyWithSymbol:@"music.note.list"
                                           title:@"No matching library items"
                                        subtitle:subtitle];
    }
    [self.page.collection reloadData];
}

- (void)showOptions:(NSString *)title
            options:(NSArray *)options
           selected:(NSString *)selected
            handler:(void (^)(NSString *))handler {
    [self.page.field resignFirstResponder];
    SCLibraryOptionsViewController *sheet = [[SCLibraryOptionsViewController alloc] initWithTitle:title
                                                                                          options:options
                                                                                         selected:selected
                                                                                          handler:handler];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
    nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    nav.sheetPresentationController.detents =
        @[ [UISheetPresentationControllerDetent mediumDetent], [UISheetPresentationControllerDetent largeDetent] ];
    nav.sheetPresentationController.prefersGrabberVisible = YES;
    nav.sheetPresentationController.preferredCornerRadius = 22;
    [self presentViewController:nav animated:YES completion:nil];
}

@end
