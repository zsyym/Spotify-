#import "SCArtistDetailViewController.h"
#import "SCArtistDetailView.h"
#import "SCCatalogDetailProvider.h"
@interface SCArtistDetailViewController ()
@property (nonatomic, strong) SCArtistDetailModel *model;
@property (nonatomic, strong) SCCatalogDetailProvider *provider;
@end
@implementation SCArtistDetailViewController

#pragma mark - Lifecycle

- (instancetype)initWithArtist:(SCArtist *)item {
    if ((self = [super initWithItem:item tracks:@[]])) {
        _model = [[SCArtistDetailModel alloc] initWithArtist:item tracks:@[] albums:@[]];
        _provider = [[SCCatalogDetailProvider alloc] initWithItem:item service:[SCNeteaseMusicService new]];
    }
    return self;
}

- (void)loadView {
    SCArtistDetailView *page = [SCArtistDetailView new];
    [page showModel:self.model];
    self.view = page;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    __weak typeof(self) weakSelf = self;
    self.provider.didChange = ^{
        [weakSelf updateDetail];
    };
    [((SCArtistDetailView *)self.view).statusButton addTarget:self
                                                       action:@selector(loadStatus)
                                             forControlEvents:UIControlEventTouchUpInside];
    [self.provider refresh];
}

#pragma mark - Actions

- (void)loadStatus {
    if (self.provider.error)
        [self.provider refresh];
    else
        [self.provider loadMoreAlbums];
}

#pragma mark - Private Methods

- (void)updateDetail {
    self.model = [[SCArtistDetailModel alloc] initWithArtist:(SCArtist *)self.provider.item
                                                      tracks:self.provider.tracks
                                                      albums:self.provider.albums];
    SCArtistDetailView *page = (id)self.view;
    [page showModel:self.model];
    [self updateItem:self.provider.item tracks:self.provider.tracks];
    NSString *status = self.provider.loading         ? @"Loading artist…"
                       : self.provider.error         ? @"Some artist data unavailable · Retry"
                       : self.provider.hasMoreAlbums ? @"Load more albums"
                       : !self.provider.tracks.count ? @"No popular tracks available"
                                                     : nil;
    [page showStatus:status
             loading:self.provider.loading
          actionable:self.provider.error != nil || self.provider.hasMoreAlbums];
}
@end
