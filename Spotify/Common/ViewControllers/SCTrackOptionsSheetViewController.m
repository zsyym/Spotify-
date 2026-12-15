#import "SCLibrarySync.h"
#import "SCTrackOptionsSheetViewController.h"
#import "SCAlbum.h"
#import "SCArtworkImageView.h"
#import "SCArtist.h"
#import "SCLibraryStore.h"
#import "SCMusicNavigation.h"
#import "SCMusicStyle.h"
#import "SCPlaybackManager.h"
#import "SCPlaylist.h"

typedef NS_ENUM(NSInteger, SCTrackSheetActionKind) {
    SCTrackSheetActionAddToPlaylist,
    SCTrackSheetActionAddToQueue,
    SCTrackSheetActionPlayNext,
    SCTrackSheetActionToggleLibrary,
    SCTrackSheetActionOpenAlbum,
    SCTrackSheetActionOpenArtist
};

@interface SCTrackSheetRowItem : NSObject

@property (nonatomic, assign) SCTrackSheetActionKind kind;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy, nullable) NSString *subtitle;
@property (nonatomic, copy) NSString *symbol;
@property (nonatomic, strong) UIColor *tintColor;

@end

@implementation SCTrackSheetRowItem
@end

@interface SCTrackOptionsSheetViewController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) SCTrack *track;
@property (nonatomic, weak) UIViewController *presenter;
@property (nonatomic, copy) NSArray<SCTrackSheetRowItem *> *rows;
@property (nonatomic, strong) SCArtworkImageView *artworkView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIView *divider;
@property (nonatomic, strong) UITableView *tableView;

@end

@implementation SCTrackOptionsSheetViewController

#pragma mark - Public Methods

+ (void)presentForTrack:(SCTrack *)track from:(UIViewController *)presenter {
    if (!track || !presenter || presenter.presentedViewController) {
        return;
    }
    SCTrackOptionsSheetViewController *sheet = [[self alloc] initWithTrack:track presenter:presenter];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    sheet.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UISheetPresentationController *presentation = sheet.sheetPresentationController;
    presentation.prefersGrabberVisible = YES;
    presentation.preferredCornerRadius = 24.0;
    if (@available(iOS 16.0, *)) {
        UISheetPresentationControllerDetent *fitted = [UISheetPresentationControllerDetent
            customDetentWithIdentifier:@"sc.trackOptions"
                              resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
                                  CGFloat contentHeight = 98.0 + sheet.rows.count * 56.0 + 20.0;
                                  return MIN(context.maximumDetentValue * 0.85, contentHeight);
                              }];
        presentation.detents = @[ fitted, [UISheetPresentationControllerDetent largeDetent] ];
    } else {
        presentation.detents =
            @[ [UISheetPresentationControllerDetent mediumDetent], [UISheetPresentationControllerDetent largeDetent] ];
    }
    [presenter presentViewController:sheet animated:![SCAnimation reduceMotionEnabled] completion:nil];
}

#pragma mark - Lifecycle

- (instancetype)initWithTrack:(SCTrack *)track presenter:(UIViewController *)presenter {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _track = track;
        _presenter = presenter;
        _rows = [self buildRows];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self setupUI];
    [self setupConstraints];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.view.backgroundColor = SCColor.surface;

    self.artworkView = [SCArtworkImageView new];
    self.artworkView.thumbnailSide = 104;
    self.artworkView.contentMode = UIViewContentModeScaleAspectFill;
    self.artworkView.clipsToBounds = YES;
    self.artworkView.layer.cornerRadius = SCCornerRadiusSM;
    self.artworkView.layer.borderWidth = 0.5;
    self.artworkView.layer.borderColor = SCColor.hairline.CGColor;
    [self.artworkView showURL:self.track.artworkURL placeholderName:self.track.artworkName];

    self.titleLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:16 weight:UIFontWeightSemibold]
                                            color:SCColor.textPrimary
                                            lines:1];
    self.titleLabel.text = self.track.title;

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSString *artistName = self.track.artist.name ?: self.track.subtitle;
    if (artistName.length) {
        [parts addObject:artistName];
    }
    if (self.track.album.title.length) {
        [parts addObject:self.track.album.title];
    }
    self.subtitleLabel = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:1];
    self.subtitleLabel.text = [parts componentsJoinedByString:@" · "];

    self.divider = [UIView new];
    self.divider.backgroundColor = SCColor.hairline;

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.backgroundColor = UIColor.clearColor;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight = 56.0;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.showsVerticalScrollIndicator = NO;
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:@"action"];

    for (UIView *subview in @[ self.artworkView, self.titleLabel, self.subtitleLabel, self.divider, self.tableView ]) {
        [self.view addSubview:subview];
    }
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.artworkView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.view.mas_safeAreaLayoutGuideTop).offset(22);
        make.left.equalTo(self.view.mas_safeAreaLayoutGuideLeft).offset(SCSpacingLG);
        make.size.mas_equalTo(CGSizeMake(52, 52));
    }];
    [self.titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.artworkView.mas_right).offset(SCSpacingSM);
        make.right.equalTo(self.view.mas_safeAreaLayoutGuideRight).offset(-SCSpacingLG);
        make.bottom.equalTo(self.artworkView.mas_centerY).offset(-1);
    }];
    [self.subtitleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.equalTo(self.titleLabel);
        make.top.equalTo(self.titleLabel.mas_bottom).offset(3);
    }];
    [self.divider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.artworkView.mas_bottom).offset(SCSpacingMD);
        make.leading.trailing.equalTo(self.view);
        make.height.mas_equalTo(0.5);
    }];
    [self.tableView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.divider.mas_bottom).offset(SCSpacingXXS);
        make.left.equalTo(self.view.mas_safeAreaLayoutGuideLeft);
        make.right.equalTo(self.view.mas_safeAreaLayoutGuideRight);
        make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideBottom);
    }];
}

#pragma mark - Delegate / DataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.rows.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"action" forIndexPath:indexPath];
    SCTrackSheetRowItem *item = self.rows[indexPath.row];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.image = [SCIcon symbolNamed:item.symbol pointSize:19 weight:UIImageSymbolWeightMedium];
    content.imageProperties.tintColor = item.tintColor;
    content.imageToTextPadding = SCSpacingMD;
    content.text = item.title;
    content.textProperties.font = SCTypography.rowTitle;
    content.textProperties.color = SCColor.textPrimary;
    content.secondaryText = item.subtitle;
    content.secondaryTextProperties.font = SCTypography.caption;
    content.secondaryTextProperties.color = SCColor.textSecondary;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, SCSpacingLG, 8, SCSpacingLG);
    cell.contentConfiguration = content;
    cell.backgroundColor = UIColor.clearColor;
    UIView *selectedBg = [UIView new];
    selectedBg.backgroundColor = SCColor.surfaceElevated;
    cell.selectedBackgroundView = selectedBg;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [SCAnimation impactLight];
    SCTrackSheetRowItem *item = self.rows[indexPath.row];
    UIViewController *presenter = self.presenter;
    SCTrack *track = self.track;
    [self dismissViewControllerAnimated:![SCAnimation reduceMotionEnabled]
                             completion:^{
                                 [self performAction:item.kind forTrack:track from:presenter];
                             }];
}

#pragma mark - Private Methods

- (NSArray<SCTrackSheetRowItem *> *)buildRows {
    NSMutableArray<SCTrackSheetRowItem *> *items = [NSMutableArray array];
    BOOL saved = [SCLibraryStore.sharedStore containsItem:self.track];

    [items addObject:[self rowWithKind:SCTrackSheetActionAddToPlaylist
                                 title:@"加入歌单"
                              subtitle:nil
                                symbol:@"music.note.list"
                             tintColor:SCColor.textPrimary]];
    [items addObject:[self rowWithKind:SCTrackSheetActionAddToQueue
                                 title:@"添加到播放队列"
                              subtitle:nil
                                symbol:@"text.badge.plus"
                             tintColor:SCColor.textPrimary]];
    [items addObject:[self rowWithKind:SCTrackSheetActionPlayNext
                                 title:@"下一首播放"
                              subtitle:nil
                                symbol:@"text.insert"
                             tintColor:SCColor.textPrimary]];
    [items addObject:[self rowWithKind:SCTrackSheetActionToggleLibrary
                                 title:(saved ? @"从资料库移除" : @"添加到资料库")subtitle:nil
                                symbol:(saved ? @"checkmark.circle.fill" : @"plus.circle")tintColor
                                      :(saved ? SCColor.primaryGreen : SCColor.textPrimary)]];

    SCAlbum *album = [self resolvedAlbum];
    if (album) {
        [items addObject:[self rowWithKind:SCTrackSheetActionOpenAlbum
                                     title:@"查看专辑"
                                  subtitle:album.title
                                    symbol:@"square.stack"
                                 tintColor:SCColor.textPrimary]];
    }

    SCArtist *artist = [self resolvedArtist];
    if (artist) {
        [items addObject:[self rowWithKind:SCTrackSheetActionOpenArtist
                                     title:@"查看艺人"
                                  subtitle:artist.name
                                    symbol:@"person.crop.circle"
                                 tintColor:SCColor.textPrimary]];
    }
    return items;
}

- (SCTrackSheetRowItem *)rowWithKind:(SCTrackSheetActionKind)kind
                               title:(NSString *)title
                            subtitle:(nullable NSString *)subtitle
                              symbol:(NSString *)symbol
                           tintColor:(UIColor *)tintColor {
    SCTrackSheetRowItem *item = [SCTrackSheetRowItem new];
    item.kind = kind;
    item.title = title;
    item.subtitle = subtitle;
    item.symbol = symbol;
    item.tintColor = tintColor;
    return item;
}

- (nullable SCAlbum *)resolvedAlbum {
    if (self.track.album) {
        return self.track.album;
    }
    if (self.track.albumIdentifier.length) {
        SCAlbum *album = [SCAlbum new];
        album.identifier = self.track.albumIdentifier;
        album.title = self.track.title;
        album.subtitle = self.track.artist.name ?: self.track.subtitle;
        album.artworkURL = self.track.artworkURL;
        album.artworkName = self.track.artworkName;
        album.artist = [self resolvedArtist];
        return album;
    }
    return nil;
}

- (nullable SCArtist *)resolvedArtist {
    return self.track.artist ?: self.track.artists.firstObject;
}

- (void)performAction:(SCTrackSheetActionKind)kind forTrack:(SCTrack *)track from:(UIViewController *)presenter {
    switch (kind) {
        case SCTrackSheetActionAddToPlaylist:
            [self showPlaylistPickerForTrack:track from:presenter];
            break;
        case SCTrackSheetActionAddToQueue:
            [SCPlaybackManager.sharedManager addTrack:track playNext:NO];
            break;
        case SCTrackSheetActionPlayNext:
            [SCPlaybackManager.sharedManager addTrack:track playNext:YES];
            break;
        case SCTrackSheetActionToggleLibrary: {
            SCLibraryStore *store = SCLibraryStore.sharedStore;
            BOOL saved = [store containsItem:track];
            [store setSaved:!saved item:track];
            break;
        }
        case SCTrackSheetActionOpenAlbum: {
            SCAlbum *album = [self resolvedAlbum];
            if (album && presenter) {
                [self navigateToItem:album from:presenter];
            }
            break;
        }
        case SCTrackSheetActionOpenArtist: {
            SCArtist *artist = [self resolvedArtist];
            if (artist && presenter) {
                [self navigateToItem:artist from:presenter];
            }
            break;
        }
    }
}

- (void)navigateToItem:(id<SCMusicItem>)item from:(UIViewController *)presenter {
    if (presenter.navigationController) {
        [SCMusicNavigation openItem:item from:presenter];
        return;
    }
    UIViewController *root = presenter.presentingViewController;
    UINavigationController *navigation = [self activeNavigationControllerFrom:root];
    if (!navigation) {
        return;
    }
    [presenter dismissViewControllerAnimated:![SCAnimation reduceMotionEnabled]
                                  completion:^{
                                      UIViewController *top = navigation.topViewController;
                                      if (top) {
                                          [SCMusicNavigation openItem:item from:top];
                                      }
                                  }];
}

- (nullable UINavigationController *)activeNavigationControllerFrom:(nullable UIViewController *)controller {
    if (!controller) {
        return nil;
    }
    if ([controller isKindOfClass:UINavigationController.class]) {
        return (UINavigationController *)controller;
    }
    if ([controller isKindOfClass:UITabBarController.class]) {
        return [self activeNavigationControllerFrom:((UITabBarController *)controller).selectedViewController];
    }
    for (UIViewController *child in controller.childViewControllers) {
        UINavigationController *found = [self activeNavigationControllerFrom:child];
        if (found) {
            return found;
        }
    }
    return nil;
}

- (void)showPlaylistPickerForTrack:(SCTrack *)track from:(UIViewController *)presenter {
    if (!presenter || presenter.presentedViewController) {
        return;
    }
    NSArray *lists = [SCLibrarySync.shared.playlists
        filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *item, NSDictionary *bindings) {
            return [item[@"role"] isEqual:@"editor"] || [item[@"user_id"] isEqual:SCAccountClient.shared.user[@"id"]];
        }]];
    UIAlertController *sheet =
        [UIAlertController alertControllerWithTitle:@"加入歌单"
                                            message:lists.count ? nil : @"请先登录并在资料库创建歌单。"
                                     preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSDictionary *list in lists) {
        [sheet addAction:[UIAlertAction
                             actionWithTitle:list[@"title"]
                                       style:UIAlertActionStyleDefault
                                     handler:^(UIAlertAction *action) {
                                         NSDictionary *op = @{
                                             @"action" : @"add",
                                             @"playlist_id" : list[@"id"],
                                             @"version" : list[@"version"],
                                             @"tracks" : @[ [@"netease:" stringByAppendingString:track.identifier] ]
                                         };
                                         [SCLibrarySync.shared
                                             writePlaylist:op
                                                completion:^(NSDictionary *result, NSString *error) {
                                                    UIAlertController *notice = [UIAlertController
                                                        alertControllerWithTitle:error ? @"未能加入歌单" : @"已加入歌单"
                                                                         message:error ?: list[@"title"]
                                                                  preferredStyle:UIAlertControllerStyleAlert];
                                                    [notice addAction:[UIAlertAction
                                                                          actionWithTitle:@"好"
                                                                                    style:UIAlertActionStyleDefault
                                                                                  handler:nil]];
                                                    [presenter presentViewController:notice
                                                                            animated:YES
                                                                          completion:nil];
                                                }];
                                     }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = presenter.view;
    sheet.popoverPresentationController.sourceRect = (CGRect){
        CGPointMake(CGRectGetMidX(presenter.view.bounds), CGRectGetMaxY(presenter.view.bounds) - 80), CGSizeMake(1, 1)};
    [presenter presentViewController:sheet animated:![SCAnimation reduceMotionEnabled] completion:nil];
}

@end
