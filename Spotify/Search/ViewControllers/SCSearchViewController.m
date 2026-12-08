#import "SCSearchViewController.h"
#import "SCCategoryCell.h"
#import "SCMusicNavigation.h"
#import "SCPlaybackManager.h"
#import "SCSearchDataProvider.h"
#import "SCSearchResultCell.h"
#import "SCSearchView.h"

typedef NS_ENUM(NSUInteger, SCSearchState) {
    SCSearchIdle,
    SCSearchLoading,
    SCSearchSuccess,
    SCSearchEmpty,
    SCSearchError,
    SCSearchLoadingMore
};

@interface SCSearchViewController () <UICollectionViewDelegateFlowLayout,
                                      UICollectionViewDataSource,
                                      UITextFieldDelegate>

@property (nonatomic, strong) SCSearchView *page;
@property (nonatomic, strong) id<SCSearchDataProviding> provider;
@property (nonatomic, copy) NSArray<id<SCMusicItem>> *items;
@property (nonatomic, copy) NSString *filter;
@property (nonatomic, copy) NSString *query;
@property (nonatomic, copy) NSString *sessionFilter;
@property (nonatomic, copy) dispatch_block_t pending;
@property (nonatomic, strong) NSURLSessionTask *task;
@property (nonatomic) NSUInteger offset;
@property (nonatomic, strong) NSURLSessionTask *wordsTask;
@property (nonatomic, strong) NSURLSessionTask *trendingTask;
@property (nonatomic) NSUInteger trendingGeneration;
@property (nonatomic) BOOL trendingLoaded;
@property (nonatomic) NSUInteger wordsGeneration;
@property (nonatomic, copy) NSString *wordsQuery;
@property (nonatomic) BOOL hasMore;
@property (nonatomic) SCSearchState state;
@property (nonatomic, assign) NSUInteger requestNumber;

@end

@implementation SCSearchViewController

#pragma mark - Lifecycle

- (instancetype)init {
    return [self initWithDataProvider:[SCRemoteSearchProvider new]];
}

- (instancetype)initWithDataProvider:(id<SCSearchDataProviding>)provider {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _provider = provider;
    }
    return self;
}

- (void)loadView {
    self.page = [SCSearchView new];
    self.view = self.page;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.filter = @"Songs";
    [self.page.collection registerClass:SCCategoryCell.class forCellWithReuseIdentifier:@"category"];
    [self.page.collection registerClass:SCSearchResultCell.class forCellWithReuseIdentifier:@"result"];
    self.page.collection.delegate = self;
    self.page.collection.dataSource = self;
    self.page.field.delegate = self;
    [self.page.field addTarget:self action:@selector(edited) forControlEvents:UIControlEventEditingChanged];
    [self.page.cancelButton addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];
    __weak typeof(self) weakSelf = self;
    self.page.filterAction = ^(NSString *filter) {
        weakSelf.filter = filter;
        [weakSelf beginSearchImmediately:YES];
    };
    self.page.stateView.actionHandler = ^{
        [weakSelf loadPage];
    };
    [self.page.statusButton addTarget:self action:@selector(loadPage) forControlEvents:UIControlEventTouchUpInside];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(playbackChanged:)
                                                 name:SCPlaybackDidChangeNotification
                                               object:SCPlaybackManager.sharedManager];
    [self.page.trendingButton addTarget:self
                                 action:@selector(retryTrending)
                       forControlEvents:UIControlEventTouchUpInside];
    [self loadWords:nil];
    [self render];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.query.length && !self.sessionFilter) {
        [self beginSearchImmediately:YES];
    }
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    [self refreshVisibleResultStates];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.pending || self.state == SCSearchLoading || self.state == SCSearchLoadingMore) {
        [self invalidateSearch];
        self.sessionFilter = nil;
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if (_pending) {
        dispatch_block_cancel(_pending);
    }
    [_task cancel];
    [_wordsTask cancel];
    [_trendingTask cancel];
}

#pragma mark - Actions

- (void)retryTrending {
    if (self.page.trendingButton.menu)
        return;
    self.trendingLoaded = NO;
    [self loadTrending];
}

- (void)playbackChanged:(NSNotification *)notification {
    if (!self.viewIfLoaded.window)
        return;
    [self refreshVisibleResultStates];
}

- (void)edited {
    if (self.page.field.markedTextRange) {
        [self invalidateSearch];
        self.query = nil;
        self.items = @[];
        self.state = SCSearchIdle;
        [self render];
        return;
    }
    [self beginSearchImmediately:NO];
}

- (void)cancel {
    self.page.field.text = @"";
    self.filter = @"Songs";
    [self.page.field resignFirstResponder];
    [self beginSearchImmediately:YES];
}

#pragma mark - Delegate / DataSource

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    if (field.markedTextRange) {
        return NO;
    }
    [self beginSearchImmediately:YES];
    [SCSearchHistory confirm:self.query];
    [field resignFirstResponder];
    [self render];
    return YES;
}

- (void)textFieldDidBeginEditing:(UITextField *)field {
    [self.page setSearchFocused:YES];
    [self setCancelButtonHidden:NO];
}

- (void)textFieldDidEndEditing:(UITextField *)field {
    [self.page setSearchFocused:NO];
    [self setCancelButtonHidden:[self browsing]];
}

- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section {
    return [self browsing] ? SCSearchDataProvider.categories.count : self.items.count;
}

- (CGSize)collectionView:(UICollectionView *)view
                    layout:(UICollectionViewLayout *)layout
    sizeForItemAtIndexPath:(NSIndexPath *)path {
    CGFloat width = CGRectGetWidth(view.bounds);
    return [self browsing] ? CGSizeMake(floor((width - SCSpacingSM) / 2), 104) : CGSizeMake(width, 66);
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    if ([self browsing]) {
        SCCategoryCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"category" forIndexPath:path];
        [cell showCategory:SCSearchDataProvider.categories[path.item] atIndex:path.item];
        return cell;
    }
    SCSearchResultCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"result" forIndexPath:path];
    id<SCMusicItem> item = self.items[path.item];
    SCPlaybackSnapshot *snapshot = SCPlaybackManager.sharedManager.snapshot;
    BOOL current =
        [(NSObject *)item isKindOfClass:SCTrack.class] && [item.identifier isEqualToString:snapshot.track.identifier];
    [cell showItem:item
            detail:[SCMusicNavigation descriptionForItem:item]
              grid:NO
           current:current
           playing:snapshot.playing];
    __weak typeof(self) weakSelf = self;
    cell.moreAction = ^(id<SCMusicItem> selected) {
        [SCMusicNavigation showOptionsFor:selected from:weakSelf];
    };
    return cell;
}

- (void)collectionView:(UICollectionView *)view didSelectItemAtIndexPath:(NSIndexPath *)path {
    [self.page.field resignFirstResponder];
    if ([self browsing]) {
        [SCAnimation impactLight];
        self.page.field.text = SCSearchDataProvider.categories[path.item];
        [self beginSearchImmediately:YES];
        return;
    }
    id<SCMusicItem> item = self.items[path.item];
    if ([(NSObject *)item isKindOfClass:SCTrack.class]) {
        NSMutableArray *queue = [NSMutableArray new];
        for (id candidate in self.items) {
            if ([candidate isKindOfClass:SCTrack.class]) {
                [queue addObject:candidate];
            }
        }
        [SCPlaybackManager.sharedManager playQueue:queue atIndex:[queue indexOfObject:item] source:@"Search"];
    } else {
        [SCMusicNavigation openItem:item from:self];
    }
}

- (void)scrollViewDidScroll:(UIScrollView *)view {
    if (self.state == SCSearchSuccess && view.contentOffset.y > 0 &&
        view.contentOffset.y + view.bounds.size.height >= view.contentSize.height - 160) {
        [self loadPage];
    }
}

#pragma mark - Private Methods

- (BOOL)browsing {
    return !self.query.length;
}

- (void)setCancelButtonHidden:(BOOL)hidden {
    if (self.page.cancelButton.hidden == hidden) {
        return;
    }
    if ([SCAnimation reduceMotionEnabled]) {
        self.page.cancelButton.hidden = hidden;
        return;
    }
    [UIView animateWithDuration:SCAnimationDurationFast
                     animations:^{
                         self.page.cancelButton.hidden = hidden;
                         [self.page.searchRow layoutIfNeeded];
                     }];
}

- (void)refreshVisibleResultStates {
    if ([self browsing]) {
        return;
    }
    SCPlaybackSnapshot *snapshot = SCPlaybackManager.sharedManager.snapshot;
    for (NSIndexPath *path in self.page.collection.indexPathsForVisibleItems) {
        if (path.item >= (NSInteger)self.items.count) {
            continue;
        }
        SCSearchResultCell *cell = (SCSearchResultCell *)[self.page.collection cellForItemAtIndexPath:path];
        if ([cell isKindOfClass:SCSearchResultCell.class]) {
            id<SCMusicItem> item = self.items[path.item];
            BOOL current = [(NSObject *)item isKindOfClass:SCTrack.class] &&
                           [item.identifier isEqualToString:snapshot.track.identifier];
            [cell showItem:item
                    detail:[SCMusicNavigation descriptionForItem:item]
                      grid:NO
                   current:current
                   playing:snapshot.playing];
        }
    }
}

- (void)invalidateSearch {
    self.requestNumber++;
    self.wordsGeneration++;
    [self.wordsTask cancel];
    self.wordsTask = nil;
    self.wordsQuery = nil;
    self.page.suggestionsButton.hidden = YES;
    if (self.pending) {
        dispatch_block_cancel(self.pending);
    }
    self.pending = nil;
    [self.task cancel];
    self.task = nil;
}

- (void)beginSearchImmediately:(BOOL)immediate {
    NSString *term =
        [self.page.field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([self.query isEqual:term] && [self.sessionFilter isEqual:self.filter]) {
        if (immediate && self.pending) {
            dispatch_block_cancel(self.pending);
            self.pending = nil;
            [self loadPage];
        }
        return;
    }
    [self invalidateSearch];
    self.query = term;
    self.sessionFilter = self.filter;
    self.offset = 0;
    self.items = @[];
    self.hasMore = term.length > 0;
    self.state = term.length ? SCSearchLoading : SCSearchIdle;
    [self render];
    [self.page.collection setContentOffset:CGPointZero animated:NO];
    if (!term.length) {
        [self loadWords:nil];
        return;
    }
    if (immediate) {
        [self loadPage];
        return;
    }
    NSUInteger generation = self.requestNumber;
    __weak typeof(self) weakSelf = self;
    self.pending = dispatch_block_create(0, ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.requestNumber != generation) {
            return;
        }
        self.pending = nil;
        [self loadPage];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), self.pending);
}

- (void)loadPage {
    if (!self.hasMore || self.task || self.pending || !self.query.length || self.state == SCSearchLoadingMore) {
        return;
    }
    NSString *term = self.query;
    [self loadWords:term];
    NSString *filter = self.filter;
    NSUInteger generation = self.requestNumber;
    NSUInteger offset = self.offset;
    self.state = offset ? SCSearchLoadingMore : SCSearchLoading;
    [self render];
    __weak typeof(self) weakSelf = self;
    self.task = [self.provider
         loadQuery:term
            filter:filter
            offset:offset
        completion:^(NSArray *items, NSUInteger total, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) self = weakSelf;
                if (!self || generation != self.requestNumber || offset != self.offset || ![term isEqual:self.query] ||
                    ![filter isEqual:self.filter]) {
                    return;
                }
                self.task = nil;
                if (error) {
                    self.state = ([error.domain isEqual:NSURLErrorDomain] && error.code == NSURLErrorCancelled)
                                     ? (self.items.count ? SCSearchSuccess : SCSearchIdle)
                                     : SCSearchError;
                } else {
                    NSMutableArray *merged = self.items.mutableCopy;
                    NSMutableSet *ids = [NSMutableSet setWithArray:[merged valueForKey:@"identifier"]];
                    for (id<SCMusicItem> item in items) {
                        if (![ids containsObject:item.identifier]) {
                            [ids addObject:item.identifier];
                            [merged addObject:item];
                        }
                    }
                    self.items = merged;
                    self.offset += items.count;
                    self.hasMore = items.count == 20 && self.offset < total;
                    self.state = merged.count ? SCSearchSuccess : SCSearchEmpty;
                }
                [self render];
            });
        }];
}

- (void)installWords:(NSArray<NSString *> *)words onButton:(UIButton *)button title:(NSString *)title {
    __weak typeof(self) weakSelf = self;
    NSMutableArray *actions = [NSMutableArray new];
    for (NSString *word in words)
        [actions addObject:[UIAction actionWithTitle:word
                                               image:nil
                                          identifier:nil
                                             handler:^(UIAction *action) {
                                                 typeof(self) self = weakSelf;
                                                 self.page.field.text = word;
                                                 [SCSearchHistory confirm:word];
                                                 [self beginSearchImmediately:YES];
                                             }]];
    button.menu = actions.count ? [UIMenu menuWithTitle:title children:actions] : nil;
    button.showsMenuAsPrimaryAction = button.menu != nil;
    button.enabled = actions.count > 0;
}

- (void)loadTrending {
    if (![self.provider respondsToSelector:@selector(loadSearchWords:completion:)]) {
        self.page.trendingButton.hidden = YES;
        return;
    }
    if (self.trendingTask || self.trendingLoaded)
        return;
    NSUInteger generation = ++self.trendingGeneration;
    __weak typeof(self) weakSelf = self;
    self.trendingTask =
        [self.provider loadSearchWords:nil
                            completion:^(NSArray<NSString *> *words, NSError *error) {
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    typeof(self) self = weakSelf;
                                    if (!self || generation != self.trendingGeneration)
                                        return;
                                    self.trendingTask = nil;
                                    self.trendingLoaded = error == nil;
                                    [self installWords:error ? @[] : words
                                              onButton:self.page.trendingButton
                                                 title:@"Trending searches"];
                                    [self.page.trendingButton setTitle:error         ? @"Trending · Retry"
                                                                       : words.count ? @"Trending"
                                                                                     : @"No trending searches"
                                                              forState:UIControlStateNormal];
                                    if (error)
                                        self.page.trendingButton.enabled = YES;
                                });
                            }];
}

- (void)loadWords:(NSString *)query {
    if (!query.length) {
        [self loadTrending];
        return;
    }
    if (![self.provider respondsToSelector:@selector(loadSearchWords:completion:)] || [self.wordsQuery isEqual:query])
        return;
    self.wordsQuery = query.copy;
    [self.wordsTask cancel];
    NSUInteger generation = ++self.wordsGeneration;
    __weak typeof(self) weakSelf = self;
    self.wordsTask = [self.provider loadSearchWords:query
                                         completion:^(NSArray<NSString *> *words, NSError *error) {
                                             dispatch_async(dispatch_get_main_queue(), ^{
                                                 typeof(self) self = weakSelf;
                                                 if (!self || generation != self.wordsGeneration)
                                                     return;
                                                 self.wordsTask = nil;
                                                 self.page.suggestionsButton.hidden = error != nil || !words.count;
                                                 [self installWords:error ? @[] : words
                                                           onButton:self.page.suggestionsButton
                                                              title:@"Search suggestions"];
                                             });
                                         }];
}

- (void)render {
    BOOL browse = [self browsing];
    self.page.filterStrip.hidden = browse;
    self.page.cancelButton.hidden = browse && !self.page.field.isFirstResponder;
    self.page.sectionTitle.text = browse ? @"Browse All" : self.filter;
    [self.page selectFilter:self.filter];

    if (self.state == SCSearchLoading && !self.items.count) {
        [self.page.stateView showLoadingWithMessage:@"Searching music…"];
    } else if (self.state == SCSearchEmpty) {
        [self.page.stateView showEmptyWithSymbol:@"magnifyingglass"
                                           title:@"No matching music"
                                        subtitle:@"Try a different keyword or switch category."];
    } else if (self.state == SCSearchError && !self.items.count) {
        [self.page.stateView showErrorWithTitle:@"Search unavailable"
                                       subtitle:@"Check your connection and try again."
                                    actionTitle:@"Retry"];
    } else {
        [self.page.stateView clear];
    }

    NSString *status = nil;
    BOOL loadingMore = NO;
    BOOL actionable = NO;
    if (self.state == SCSearchError && self.items.count > 0) {
        status = @"Couldn’t load more · Retry";
        actionable = YES;
    } else if (self.state == SCSearchLoadingMore) {
        status = @"Loading more…";
        loadingMore = YES;
    } else if (self.state == SCSearchSuccess && self.hasMore) {
        status = @"Load more";
        actionable = YES;
    }
    [self.page setStatusTitle:status loading:loadingMore enabled:actionable];

    __weak typeof(self) weakSelf = self;
    NSMutableArray *menu = [NSMutableArray array];
    for (NSString *term in SCSearchHistory.entries) {
        UIAction *search = [UIAction actionWithTitle:@"Search"
                                               image:[UIImage systemImageNamed:@"magnifyingglass"]
                                          identifier:nil
                                             handler:^(UIAction *action) {
                                                 weakSelf.page.field.text = term;
                                                 [SCSearchHistory confirm:term];
                                                 [weakSelf beginSearchImmediately:YES];
                                                 [weakSelf render];
                                             }];
        UIAction *remove = [UIAction actionWithTitle:@"Delete"
                                               image:[UIImage systemImageNamed:@"trash"]
                                          identifier:nil
                                             handler:^(UIAction *action) {
                                                 [SCSearchHistory remove:term];
                                                 [weakSelf render];
                                             }];
        remove.attributes = UIMenuElementAttributesDestructive;
        [menu addObject:[UIMenu menuWithTitle:term children:@[ search, remove ]]];
    }
    self.page.historyButton.hidden = !menu.count;
    UIAction *clear = [UIAction actionWithTitle:@"Clear history"
                                          image:[UIImage systemImageNamed:@"xmark.circle"]
                                     identifier:nil
                                        handler:^(UIAction *action) {
                                            [SCSearchHistory clear];
                                            [weakSelf render];
                                        }];
    clear.attributes = UIMenuElementAttributesDestructive;
    [menu addObject:clear];
    self.page.historyButton.menu = [UIMenu menuWithChildren:menu];
    [self.page.collection reloadData];
}

@end
