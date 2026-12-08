#import "SCHomeThreeRowColumnCell.h"
#import "SCArtist.h"
#import "SCArtworkImageView.h"
#import "SCLibraryStore.h"
#import "SCMusicStyle.h"
#import "SCTrack.h"

@interface SCHomeThreeRowItemCell : UITableViewCell

@property (nonatomic, copy, nullable) void (^libraryAction)(void);
@property (nonatomic, copy, nullable) void (^queueAction)(void);
@property (nonatomic, copy, nullable) void (^moreAction)(void);

- (void)configureWithItem:(id<SCMusicItem>)item
               artistMode:(BOOL)artistMode
                  current:(BOOL)current
                  playing:(BOOL)playing
                    saved:(BOOL)saved
                isLastRow:(BOOL)isLastRow;
- (void)updateStateWithArtistMode:(BOOL)artistMode current:(BOOL)current playing:(BOOL)playing saved:(BOOL)saved;

@end

@interface SCHomeThreeRowItemCell ()

@property (nonatomic, strong) SCArtworkImageView *coverView;
@property (nonatomic, strong) UIImageView *playingIndicator;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIStackView *titleRow;
@property (nonatomic, strong) UIStackView *textStack;
@property (nonatomic, strong) UIButton *followButton;
@property (nonatomic, strong) UIButton *libraryButton;
@property (nonatomic, strong) UIButton *queueButton;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, strong) UIStackView *actionsStack;
@property (nonatomic, strong) UIView *separatorView;
@property (nonatomic, assign) NSUInteger queueFeedbackToken;

@end

@implementation SCHomeThreeRowItemCell

#pragma mark - Lifecycle

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        return nil;
    }
    [self setupUI];
    [self setupConstraints];
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.queueFeedbackToken++;
    [self.coverView cancelArtworkLoad];
    [SCIcon setSymbol:@"text.badge.plus" onButton:self.queueButton accessibilityLabel:@"Add to queue" animated:NO];
    self.queueButton.tintColor = SCColor.textSecondary;
    self.libraryAction = nil;
    self.queueAction = nil;
    self.moreAction = nil;
}

#pragma mark - Public Methods

- (void)configureWithItem:(id<SCMusicItem>)item
               artistMode:(BOOL)artistMode
                  current:(BOOL)current
                  playing:(BOOL)playing
                    saved:(BOOL)saved
                isLastRow:(BOOL)isLastRow {
    NSURL *artworkURL = [item respondsToSelector:@selector(artworkURL)] ? item.artworkURL : nil;
    [self.coverView showURL:artworkURL placeholderName:item.artworkName];
    self.coverView.layer.cornerRadius = artistMode ? 24.0 : SCCornerRadiusSM;

    NSString *title = item.title;
    NSString *subtitle = item.subtitle;
    if (artistMode && [(NSObject *)item isKindOfClass:SCArtist.class]) {
        SCArtist *artist = (SCArtist *)item;
        title = artist.name.length ? artist.name : item.title;
        subtitle = item.subtitle.length ? item.subtitle : @"艺人";
    } else if ([(NSObject *)item isKindOfClass:SCTrack.class]) {
        SCTrack *track = (SCTrack *)item;
        subtitle = track.artist.name.length ? track.artist.name : track.subtitle;
    }

    self.titleLabel.text = title;
    self.subtitleLabel.text = subtitle;
    [self updateStateWithArtistMode:artistMode current:current playing:playing saved:saved];

    self.moreButton.accessibilityLabel = [NSString stringWithFormat:@"More options for %@", title ?: @""];
    self.separatorView.hidden = isLastRow;
}

- (void)updateStateWithArtistMode:(BOOL)artistMode current:(BOOL)current playing:(BOOL)playing saved:(BOOL)saved {
    self.titleLabel.textColor = (!artistMode && current) ? SCColor.primaryGreen : SCColor.textPrimary;
    self.playingIndicator.hidden = artistMode || !current;
    if (!self.playingIndicator.hidden) {
        self.playingIndicator.image = [SCIcon symbolNamed:(playing ? @"waveform" : @"pause.fill")
                                                pointSize:12
                                                   weight:UIImageSymbolWeightSemibold];
    }
    self.followButton.hidden = !artistMode;
    self.libraryButton.hidden = artistMode;
    self.queueButton.hidden = artistMode;
    self.moreButton.hidden = artistMode;
    if (artistMode) {
        UIButtonConfiguration *config = self.followButton.configuration;
        config.title = saved ? @"已关注" : @"关注";
        config.baseForegroundColor = saved ? SCColor.primaryGreen : SCColor.textPrimary;
        config.background.backgroundColor =
            saved ? [SCColor.primaryGreen colorWithAlphaComponent:0.16] : UIColor.clearColor;
        config.background.strokeColor = saved ? [SCColor.primaryGreen colorWithAlphaComponent:0.45]
                                              : [SCColor.textPrimary colorWithAlphaComponent:0.35];
        config.background.strokeWidth = 1.0;
        config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
            NSMutableDictionary *attrs = incoming.mutableCopy;
            attrs[NSFontAttributeName] = [SCTypography scaledFontOfSize:12 weight:UIFontWeightSemibold];
            return attrs;
        };
        self.followButton.configuration = config;
        self.followButton.accessibilityLabel = saved ? @"取消关注" : @"关注艺人";
    } else {
        [SCIcon setSymbol:(saved ? @"checkmark.circle.fill" : @"plus.circle")
                      onButton:self.libraryButton
            accessibilityLabel:(saved ? @"Remove from library" : @"Add to library")animated:NO];
        self.libraryButton.tintColor = saved ? SCColor.primaryGreen : SCColor.textSecondary;
    }
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = UIColor.clearColor;
    self.contentView.backgroundColor = UIColor.clearColor;
    UIView *selectedBg = [UIView new];
    selectedBg.backgroundColor = [SCColor.surface colorWithAlphaComponent:0.75];
    selectedBg.layer.cornerRadius = SCCornerRadiusMD;
    self.selectedBackgroundView = selectedBg;

    self.coverView = [SCArtworkImageView new];
    self.coverView.thumbnailSide = 96;
    self.coverView.contentMode = UIViewContentModeScaleAspectFill;
    self.coverView.layer.cornerRadius = SCCornerRadiusSM;
    self.coverView.layer.borderWidth = 0.5;
    self.coverView.layer.borderColor = SCColor.hairline.CGColor;
    self.coverView.clipsToBounds = YES;

    self.playingIndicator = [UIImageView new];
    self.playingIndicator.tintColor = SCColor.primaryGreen;
    self.playingIndicator.contentMode = UIViewContentModeScaleAspectFit;
    self.playingIndicator.hidden = YES;
    [self.playingIndicator setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.playingIndicator setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                           forAxis:UILayoutConstraintAxisHorizontal];

    self.titleLabel = [SCTypography labelWithFont:SCTypography.rowTitle color:SCColor.textPrimary lines:1];
    self.subtitleLabel = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:1];

    self.titleRow = [[UIStackView alloc] initWithArrangedSubviews:@[ self.playingIndicator, self.titleLabel ]];
    self.titleRow.alignment = UIStackViewAlignmentCenter;
    self.titleRow.spacing = 6;

    self.textStack = [[UIStackView alloc] initWithArrangedSubviews:@[ self.titleRow, self.subtitleLabel ]];
    self.textStack.axis = UILayoutConstraintAxisVertical;
    self.textStack.spacing = 3;

    UIButtonConfiguration *followConfig = [UIButtonConfiguration plainButtonConfiguration];
    followConfig.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    followConfig.contentInsets = NSDirectionalEdgeInsetsMake(5, 14, 5, 14);
    self.followButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.followButton.configuration = followConfig;
    self.followButton.hidden = YES;
    [self.followButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.followButton setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                       forAxis:UILayoutConstraintAxisHorizontal];
    [self.followButton addTarget:self action:@selector(handleFollowTap) forControlEvents:UIControlEventTouchUpInside];

    self.libraryButton = [SCIcon iconButtonWithSymbol:@"plus.circle"
                                            pointSize:17
                                               weight:UIImageSymbolWeightMedium
                                            tintColor:SCColor.textSecondary
                                   accessibilityLabel:@"Add to library"];
    [self.libraryButton addTarget:self action:@selector(handleLibraryTap) forControlEvents:UIControlEventTouchUpInside];

    self.queueButton = [SCIcon iconButtonWithSymbol:@"text.badge.plus"
                                          pointSize:16
                                             weight:UIImageSymbolWeightMedium
                                          tintColor:SCColor.textSecondary
                                 accessibilityLabel:@"Add to queue"];
    [self.queueButton addTarget:self action:@selector(handleQueueTap) forControlEvents:UIControlEventTouchUpInside];

    self.moreButton = [SCIcon iconButtonWithSymbol:@"ellipsis"
                                         pointSize:16
                                            weight:UIImageSymbolWeightMedium
                                         tintColor:SCColor.textSecondary
                                accessibilityLabel:@"More options"];
    [self.moreButton addTarget:self action:@selector(handleMoreTap) forControlEvents:UIControlEventTouchUpInside];

    self.actionsStack = [[UIStackView alloc]
        initWithArrangedSubviews:@[ self.followButton, self.libraryButton, self.queueButton, self.moreButton ]];
    self.actionsStack.alignment = UIStackViewAlignmentCenter;
    self.actionsStack.spacing = 2;

    self.separatorView = [UIView new];
    self.separatorView.backgroundColor = SCColor.hairline;
    self.separatorView.userInteractionEnabled = NO;

    for (UIView *view in @[ self.coverView, self.textStack, self.actionsStack, self.separatorView ]) {
        [self.contentView addSubview:view];
    }
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.coverView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.contentView).offset(SCSpacingXXS);
        make.centerY.equalTo(self.contentView);
        make.size.mas_equalTo(CGSizeMake(48, 48));
    }];
    [self.actionsStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.contentView);
        make.centerY.equalTo(self.contentView);
    }];
    [self.followButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(30);
    }];
    for (UIButton *button in @[ self.libraryButton, self.queueButton, self.moreButton ]) {
        [button mas_makeConstraints:^(MASConstraintMaker *make) {
            make.size.mas_equalTo(CGSizeMake(32, 44));
        }];
    }
    [self.textStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.coverView.mas_trailing).offset(SCSpacingSM);
        make.trailing.equalTo(self.actionsStack.mas_leading).offset(-SCSpacingXXS);
        make.centerY.equalTo(self.contentView);
    }];
    [self.separatorView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.textStack);
        make.trailing.equalTo(self.contentView).offset(-SCSpacingXS);
        make.bottom.equalTo(self.contentView);
        make.height.mas_equalTo(0.5);
    }];
}

#pragma mark - Actions

- (void)handleFollowTap {
    [SCAnimation impactLight];
    [SCAnimation animatePopOnView:self.followButton];
    if (self.libraryAction) {
        self.libraryAction();
    }
}

- (void)handleLibraryTap {
    [SCAnimation impactLight];
    [SCAnimation animatePopOnView:self.libraryButton];
    if (self.libraryAction) {
        self.libraryAction();
    }
}

- (void)handleQueueTap {
    [SCAnimation impactLight];
    [SCAnimation animatePopOnView:self.queueButton];
    NSUInteger token = ++self.queueFeedbackToken;
    [SCIcon setSymbol:@"checkmark" onButton:self.queueButton accessibilityLabel:@"Added to queue" animated:YES];
    self.queueButton.tintColor = SCColor.primaryGreen;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.85 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.queueFeedbackToken != token) {
            return;
        }
        [SCIcon setSymbol:@"text.badge.plus" onButton:self.queueButton accessibilityLabel:@"Add to queue" animated:YES];
        self.queueButton.tintColor = SCColor.textSecondary;
    });
    if (self.queueAction) {
        self.queueAction();
    }
}

- (void)handleMoreTap {
    [SCAnimation impactLight];
    if (self.moreAction) {
        self.moreAction();
    }
}

@end

@interface SCHomeThreeRowColumnCell () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy) NSArray<id<SCMusicItem>> *items;
@property (nonatomic, assign) BOOL artistMode;
@property (nonatomic, copy, nullable) NSString *currentTrackID;
@property (nonatomic, assign) BOOL playing;

@end

@implementation SCHomeThreeRowColumnCell

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) {
        return nil;
    }
    _items = @[];
    [self setupUI];
    [self setupConstraints];
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.selectRowAction = nil;
    self.libraryAction = nil;
    self.queueAction = nil;
    self.moreAction = nil;
    self.items = @[];
    [self.tableView reloadData];
}

#pragma mark - Public Methods

- (void)configureWithItems:(NSArray<id<SCMusicItem>> *)items
                artistMode:(BOOL)artistMode
            currentTrackID:(nullable NSString *)trackID
                   playing:(BOOL)playing {
    self.items = [items copy] ?: @[];
    self.artistMode = artistMode;
    self.currentTrackID = [trackID copy];
    self.playing = playing;
    [self.tableView reloadData];
}

- (void)refreshVisibleRowsWithCurrentTrackID:(nullable NSString *)trackID playing:(BOOL)playing {
    self.currentTrackID = [trackID copy];
    self.playing = playing;
    for (NSIndexPath *path in self.tableView.indexPathsForVisibleRows) {
        if (path.row >= (NSInteger)self.items.count) {
            continue;
        }
        SCHomeThreeRowItemCell *cell = (SCHomeThreeRowItemCell *)[self.tableView cellForRowAtIndexPath:path];
        if (![cell isKindOfClass:SCHomeThreeRowItemCell.class]) {
            continue;
        }
        id<SCMusicItem> item = self.items[path.row];
        BOOL current =
            !self.artistMode && self.currentTrackID.length > 0 && [item.identifier isEqualToString:self.currentTrackID];
        BOOL saved = [SCLibraryStore.sharedStore containsItem:item];
        [cell updateStateWithArtistMode:self.artistMode current:current playing:self.playing saved:saved];
    }
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = UIColor.clearColor;
    self.contentView.backgroundColor = UIColor.clearColor;

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.backgroundColor = UIColor.clearColor;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.scrollEnabled = NO;
    self.tableView.bounces = NO;
    self.tableView.delaysContentTouches = NO;
    self.tableView.rowHeight = SCHomeThreeRowHeight;
    self.tableView.showsVerticalScrollIndicator = NO;
    self.tableView.showsHorizontalScrollIndicator = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.tableView registerClass:SCHomeThreeRowItemCell.class forCellReuseIdentifier:@"row"];
    [self.contentView addSubview:self.tableView];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.tableView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.contentView);
    }];
}

#pragma mark - Delegate / DataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    SCHomeThreeRowItemCell *cell = [tableView dequeueReusableCellWithIdentifier:@"row" forIndexPath:indexPath];
    id<SCMusicItem> item = self.items[indexPath.row];
    BOOL current =
        !self.artistMode && self.currentTrackID.length > 0 && [item.identifier isEqualToString:self.currentTrackID];
    BOOL saved = [SCLibraryStore.sharedStore containsItem:item];
    BOOL isLastRow = (indexPath.row + 1 == (NSInteger)self.items.count);
    [cell configureWithItem:item
                 artistMode:self.artistMode
                    current:current
                    playing:self.playing
                      saved:saved
                  isLastRow:isLastRow];

    __weak typeof(self) weakSelf = self;
    NSInteger rowIndex = indexPath.row;
    cell.libraryAction = ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (self && self.libraryAction) {
            self.libraryAction(rowIndex, item);
        }
    };
    cell.queueAction = ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (self && self.queueAction) {
            self.queueAction(rowIndex, item);
        }
    };
    cell.moreAction = ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (self && self.moreAction) {
            self.moreAction(rowIndex, item);
        }
    };
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.items.count) {
        return;
    }
    id<SCMusicItem> item = self.items[indexPath.row];
    if (self.selectRowAction) {
        self.selectRowAction(indexPath.row, item);
    }
}

@end
