#import "SCAlbumDetailViewController.h"
#import "SCAlbumDetailView.h"
#import "SCMusicNavigation.h"
#import "SCCatalogDetailProvider.h"
@interface SCAlbumDetailViewController ()
@property (nonatomic, strong) SCAlbumDetailModel *model;
@property (nonatomic, strong) SCCatalogDetailProvider *provider;
@end
@implementation SCAlbumDetailViewController

#pragma mark - Lifecycle

- (instancetype)initWithAlbum:(SCAlbum *)item {
    if ((self = [super initWithItem:item tracks:item.tracks])) {
        _model = [[SCAlbumDetailModel alloc] initWithAlbum:item];
        _provider = [[SCCatalogDetailProvider alloc] initWithItem:item service:[SCNeteaseMusicService new]];
    }
    return self;
}

- (void)loadView {
    SCAlbumDetailView *page = [SCAlbumDetailView new];
    [page showModel:self.model];
    __weak typeof(self) weakSelf = self;
    page.openArtist = ^{
        if (weakSelf.model.album.artist.identifier.length)
            [SCMusicNavigation openItem:weakSelf.model.album.artist from:weakSelf];
    };
    self.view = page;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    __weak typeof(self) weakSelf = self;
    self.provider.didChange = ^{
        [weakSelf updateDetail];
    };
    [((SCAlbumDetailView *)self.view).statusButton addTarget:self.provider
                                                      action:@selector(refresh)
                                            forControlEvents:UIControlEventTouchUpInside];
    [self.provider refresh];
}

#pragma mark - Private Methods

- (void)updateDetail {
    self.model = [[SCAlbumDetailModel alloc] initWithAlbum:(SCAlbum *)self.provider.item];
    SCAlbumDetailView *page = (id)self.view;
    [page showModel:self.model];
    [self updateItem:self.provider.item tracks:self.provider.tracks];
    NSString *status = self.provider.loading         ? @"Loading album…"
                       : self.provider.error         ? @"Album unavailable · Retry"
                       : !self.provider.tracks.count ? @"No tracks available"
                                                     : nil;
    [page showStatus:status loading:self.provider.loading actionable:self.provider.error != nil];
}
@end
