#import "SCSearchViewController.h"
#import "SCSearchView.h"
#import "SCCategoryCell.h"
#import "SCSearchResultCell.h"
#import "SCSearchDataProvider.h"
#import "SCMusicNavigation.h"
#import "SCPlaybackManager.h"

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
@property (nonatomic) BOOL hasMore;
@property (nonatomic) SCSearchState state;
@property (nonatomic, assign) NSUInteger requestNumber;
@end
@implementation SCSearchViewController

#pragma mark - Lifecycle

- (instancetype)init {
    return [self initWithDataProvider:[SCSearchDataProvider new]];
}

- (instancetype)initWithDataProvider:(id<SCSearchDataProviding>)provider {
    if ((self = [super initWithNibName:nil bundle:nil]))
        _provider = provider;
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
    [self.page.statusButton addTarget:self action:@selector(loadPage) forControlEvents:UIControlEventTouchUpInside];
    [self render];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.query.length && !self.sessionFilter)
        [self beginSearchImmediately:YES];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
}

#pragma mark - Actions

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

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    if (field.markedTextRange)
        return NO;
    [self beginSearchImmediately:YES];
    [SCSearchHistory confirm:self.query];
    [field resignFirstResponder];
    [self render];
    return YES;
}

- (void)textFieldDidBeginEditing:(UITextField *)field {
    self.page.cancelButton.hidden = NO;
}

- (void)textFieldDidEndEditing:(UITextField *)field {
    self.page.cancelButton.hidden = [self browsing];
}

- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section {
    return [self browsing] ? SCSearchDataProvider.categories.count : self.items.count;
}

- (CGSize)collectionView:(UICollectionView *)view
                    layout:(UICollectionViewLayout *)layout
    sizeForItemAtIndexPath:(NSIndexPath *)path {
    CGFloat width = CGRectGetWidth(view.bounds);
    return [self browsing] ? CGSizeMake(floor((width - 10) / 2), 100) : CGSizeMake(width, 66);
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    if ([self browsing]) {
        SCCategoryCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"category" forIndexPath:path];
        [cell showCategory:SCSearchDataProvider.categories[path.item] atIndex:path.item];
        return cell;
    }
    SCSearchResultCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"result" forIndexPath:path];
    id<SCMusicItem> item = self.items[path.item];
    [cell showItem:item detail:[SCMusicNavigation descriptionForItem:item] grid:NO];
    __weak typeof(self) weakSelf = self;
    cell.moreAction = ^(id<SCMusicItem> selected) {
        [SCMusicNavigation showOptionsFor:selected from:weakSelf];
    };
    return cell;
}

- (void)collectionView:(UICollectionView *)view didSelectItemAtIndexPath:(NSIndexPath *)path {
    [self.page.field resignFirstResponder];
    if ([self browsing]) {
        self.page.field.text = SCSearchDataProvider.categories[path.item];
        [self beginSearchImmediately:YES];
        return;
    }
    id<SCMusicItem> item = self.items[path.item];
    if ([(NSObject *)item isKindOfClass:SCTrack.class]) {
        NSMutableArray *queue = [NSMutableArray new];
        for (id candidate in self.items)
            if ([candidate isKindOfClass:SCTrack.class])
                [queue addObject:candidate];
        [SCPlaybackManager.sharedManager playQueue:queue atIndex:[queue indexOfObject:item] source:@"Search"];
    } else
        [SCMusicNavigation openItem:item from:self];
}

#pragma mark - Private Methods

- (BOOL)browsing {
    return !self.query.length;
}

- (void)invalidateSearch {
    self.requestNumber++;
    if (self.pending)
        dispatch_block_cancel(self.pending);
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
    if (!term.length)
        return;
    if (immediate) {
        [self loadPage];
        return;
    }
    NSUInteger generation = self.requestNumber;
    __weak typeof(self) weakSelf = self;
    self.pending = dispatch_block_create(0, ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.requestNumber != generation)
            return;
        self.pending = nil;
        [self loadPage];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), self.pending);
}

- (void)loadPage {
    if (!self.hasMore || self.task || self.pending || !self.query.length || self.state == SCSearchLoadingMore)
        return;
    NSString *term = self.query, *filter = self.filter;
    NSUInteger generation = self.requestNumber, offset = self.offset;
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
                    ![filter isEqual:self.filter])
                    return;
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

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.pending || self.state == SCSearchLoading || self.state == SCSearchLoadingMore) {
        [self invalidateSearch];
        self.sessionFilter = nil;
    }
}

- (void)dealloc {
    if (_pending)
        dispatch_block_cancel(_pending);
    [_task cancel];
}

- (void)scrollViewDidScroll:(UIScrollView *)view {
    if (self.state == SCSearchSuccess && view.contentOffset.y > 0 &&
        view.contentOffset.y + view.bounds.size.height >= view.contentSize.height - 160)
        [self loadPage];
}

- (void)render {
    BOOL browse = [self browsing];
    self.page.filterStrip.hidden = browse;
    self.page.cancelButton.hidden = browse && !self.page.field.isFirstResponder;
    self.page.sectionTitle.text = browse ? @"Browse All" : self.filter;
    [self.page selectFilter:self.filter];
    self.page.emptyLabel.text = self.state == SCSearchLoading ? @"Searching…"
                                : self.state == SCSearchEmpty ? @"No matching music"
                                                              : nil;
    NSString *status = self.state == SCSearchError
                           ? (self.offset ? @"Couldn’t load more · Retry" : @"Search unavailable · Retry")
                       : self.state == SCSearchLoadingMore             ? @"Loading more…"
                       : self.state == SCSearchSuccess && self.hasMore ? @"Load more"
                                                                       : nil;
    self.page.statusButton.hidden = !status;
    self.page.statusButton.enabled = self.state == SCSearchError || self.state == SCSearchSuccess;
    [self.page.statusButton setTitle:status forState:UIControlStateNormal];
    __weak typeof(self) weakSelf = self;
    NSMutableArray *menu = [NSMutableArray array];
    for (NSString *term in SCSearchHistory.entries) {
        UIAction *search = [UIAction actionWithTitle:@"Search"
                                               image:nil
                                          identifier:nil
                                             handler:^(UIAction *a) {
                                                 weakSelf.page.field.text = term;
                                                 [SCSearchHistory confirm:term];
                                                 [weakSelf beginSearchImmediately:YES];
                                                 [weakSelf render];
                                             }];
        UIAction *remove = [UIAction actionWithTitle:@"Delete"
                                               image:nil
                                          identifier:nil
                                             handler:^(UIAction *a) {
                                                 [SCSearchHistory remove:term];
                                                 [weakSelf render];
                                             }];
        [menu addObject:[UIMenu menuWithTitle:term children:@[ search, remove ]]];
    }
    self.page.historyButton.hidden = !menu.count;
    [menu addObject:[UIAction actionWithTitle:@"Clear history"
                                        image:nil
                                   identifier:nil
                                      handler:^(UIAction *a) {
                                          [SCSearchHistory clear];
                                          [weakSelf render];
                                      }]];
    self.page.historyButton.menu = [UIMenu menuWithChildren:menu];
    [self.page.collection reloadData];
}
@end
