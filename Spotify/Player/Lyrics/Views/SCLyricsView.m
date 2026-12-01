#import "SCLyricsView.h"
#import "SCArtworkImageView.h"
#import "SCLyricsLineCell.h"
#import "SCPlayerStyle.h"

@interface SCLyricsView () <UITableViewDelegate, UITableViewDataSource>

@property (nonatomic, strong) SCArtworkImageView *miniArtwork;
@property (nonatomic, strong) UILabel *song;
@property (nonatomic, strong) UILabel *artist;
@property (nonatomic, strong) UIStackView *top;
@property (nonatomic, strong) UIView *tableContainer;
@property (nonatomic, strong) CAGradientLayer *fadeMask;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) SCStateView *stateView;
@property (nonatomic, strong) UIButton *resume;
@property (nonatomic, strong) UIVisualEffectView *dockBlur;
@property (nonatomic, strong) UIButton *translation;
@property (nonatomic, strong) UIView *playShadow;
@property (nonatomic, strong) SCLyricsModel *model;
@property (nonatomic, assign) NSInteger current;
@property (nonatomic, assign) BOOL follows;
@property (nonatomic, assign) BOOL translated;
@property (nonatomic, assign) NSUInteger ambientToken;

@end

@implementation SCLyricsView

#pragma mark - Lifecycle

+ (Class)layerClass {
    return CAGradientLayer.class;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _current = NSNotFound;
        _follows = YES;
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.fadeMask.frame = self.tableContainer.bounds;
    self.playShadow.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:self.playShadow.bounds].CGPath;
    [CATransaction commit];
}

#pragma mark - Public Methods

- (void)beginTrack:(SCPlaybackTrack *)track {
    [self updateAmbientGradientFromImage:nil cacheKey:nil];
    self.song.text = track.title;
    self.artist.text = track.artistName ?: track.subtitle;
    NSString *cacheKey = track.artworkURL.absoluteString ?: (track.artworkName ?: track.identifier);
    __weak typeof(self) weakSelf = self;
    [self.miniArtwork showURL:track.artworkURL
              placeholderName:track.artworkName
                   completion:^(UIImage *image) {
                       [weakSelf updateAmbientGradientFromImage:image cacheKey:cacheKey];
                   }];
    [self display:nil];
    if (track) {
        [self.stateView showLoadingWithMessage:@"Loading lyrics…"];
    } else {
        [self.stateView showEmptyWithSymbol:@"quote.bubble"
                                      title:@"No lyrics available"
                                   subtitle:@"Lyrics aren’t available for this song."];
    }
}

- (void)display:(SCLyricsModel *)model {
    self.model = model;
    self.current = NSNotFound;
    self.follows = YES;
    self.translated = model.hasTranslation;
    self.translation.hidden = !model.hasTranslation;
    [self updateTranslationButtonAppearance];
    self.resume.hidden = YES;

    if (model.lines.count > 0) {
        [self.stateView clear];
    } else if (model != nil) {
        NSString *subtitle = model.kind == SCLyricsInvalid ? @"These lyrics couldn’t be read."
                                                           : @"Lyrics aren’t available for this song.";
        [self.stateView showEmptyWithSymbol:@"quote.bubble" title:@"Lyrics unavailable" subtitle:subtitle];
    }
    [self.table setContentOffset:CGPointZero animated:NO];
    [self.table reloadData];
}

- (void)highlight:(NSInteger)index {
    if (index == self.current) {
        return;
    }
    self.current = index;
    for (NSIndexPath *path in self.table.indexPathsForVisibleRows) {
        SCLyricsLineCell *cell = (SCLyricsLineCell *)[self.table cellForRowAtIndexPath:path];
        if ([cell isKindOfClass:SCLyricsLineCell.class]) {
            [self configureCell:cell row:path.row animated:YES];
        }
    }
    if (self.follows) {
        [self scrollToCurrent];
    }
}

- (void)renderPlayback:(SCPlaybackSnapshot *)state {
    [SCIcon setSymbol:(state.wantsPlayback ? @"pause.fill" : @"play.fill")
                  onButton:self.play
        accessibilityLabel:(state.wantsPlayback ? @"Pause" : @"Play")animated:YES];
    [self.progress render:state];
}

#pragma mark - UI Setup

- (void)setupUI {
    [SCGradient applyThreeStopAmbientGradientToLayer:(CAGradientLayer *)self.layer
                                            topColor:[SCGradient defaultAmbientColor]
                                         bottomColor:SCColor.deepBackground
                                            animated:NO];

    self.miniArtwork = [SCArtworkImageView new];
    self.miniArtwork.contentMode = UIViewContentModeScaleAspectFill;
    self.miniArtwork.clipsToBounds = YES;
    self.miniArtwork.layer.cornerRadius = SCCornerRadiusSM;
    self.miniArtwork.layer.borderWidth = 0.5;
    self.miniArtwork.layer.borderColor = SCColor.glassBorder.CGColor;

    self.song = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:15 weight:UIFontWeightSemibold]
                                      color:SCColor.textPrimary
                                      lines:1];
    self.artist = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:12 weight:UIFontWeightRegular]
                                        color:[UIColor colorWithWhite:1.0 alpha:0.70]
                                        lines:1];
    UIStackView *titles = [[UIStackView alloc] initWithArrangedSubviews:@[ self.song, self.artist ]];
    titles.axis = UILayoutConstraintAxisVertical;
    titles.spacing = 2;

    _share = [SCIcon glassCircleButtonWithSymbol:@"square.and.arrow.up" pointSize:14 accessibilityLabel:@"Share track"];
    _back = [SCIcon glassCircleButtonWithSymbol:@"chevron.down" pointSize:14 accessibilityLabel:@"Close lyrics"];

    self.top = [[UIStackView alloc] initWithArrangedSubviews:@[ self.miniArtwork, titles, _share, _back ]];
    self.top.alignment = UIStackViewAlignmentCenter;
    self.top.spacing = SCSpacingSM;
    [self.top setCustomSpacing:SCSpacingXS afterView:_share];
    [self addSubview:self.top];

    self.tableContainer = [UIView new];
    self.tableContainer.backgroundColor = UIColor.clearColor;
    self.fadeMask = [CAGradientLayer layer];
    self.fadeMask.colors = @[
        (id)UIColor.clearColor.CGColor,
        (id)UIColor.blackColor.CGColor,
        (id)UIColor.blackColor.CGColor,
        (id)UIColor.clearColor.CGColor
    ];
    self.fadeMask.locations = @[ @0.0, @0.07, @0.91, @1.0 ];
    self.tableContainer.layer.mask = self.fadeMask;
    [self addSubview:self.tableContainer];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.backgroundColor = UIColor.clearColor;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.delegate = self;
    self.table.dataSource = self;
    self.table.rowHeight = UITableViewAutomaticDimension;
    self.table.estimatedRowHeight = 96;
    self.table.showsVerticalScrollIndicator = NO;
    self.table.contentInset = UIEdgeInsetsMake(36, 0, 64, 0);
    [self.table registerClass:SCLyricsLineCell.class forCellReuseIdentifier:NSStringFromClass(SCLyricsLineCell.class)];
    [self.tableContainer addSubview:self.table];

    self.stateView = [SCStateView new];
    [self addSubview:self.stateView];

    self.resume = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *resumeConfig = [UIButtonConfiguration plainButtonConfiguration];
    resumeConfig.title = @"Back to current lyric";
    resumeConfig.image = [SCIcon symbolNamed:@"arrow.down.to.line" pointSize:11 weight:UIImageSymbolWeightSemibold];
    resumeConfig.imagePadding = 6;
    resumeConfig.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    resumeConfig.baseForegroundColor = SCColor.deepBackground;
    resumeConfig.background.backgroundColor = SCColor.primaryGreen;
    resumeConfig.contentInsets = NSDirectionalEdgeInsetsMake(7, 14, 7, 14);
    resumeConfig.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *attrs = incoming.mutableCopy;
        attrs[NSFontAttributeName] = [SCTypography scaledFontOfSize:12 weight:UIFontWeightSemibold];
        return attrs;
    };
    self.resume.configuration = resumeConfig;
    self.resume.hidden = YES;
    [self.resume addTarget:self action:@selector(resumeFollowing) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.resume];

    UIBlurEffect *dockEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark];
    self.dockBlur = [[UIVisualEffectView alloc] initWithEffect:dockEffect];
    self.dockBlur.layer.cornerRadius = SCCornerRadiusXL;
    self.dockBlur.layer.borderWidth = 0.5;
    self.dockBlur.layer.borderColor = SCColor.glassBorder.CGColor;
    self.dockBlur.clipsToBounds = YES;
    [self addSubview:self.dockBlur];

    _progress = [SCPlayerProgressView new];

    self.playShadow = [UIView new];
    self.playShadow.layer.shadowColor = UIColor.blackColor.CGColor;
    self.playShadow.layer.shadowOpacity = 0.35;
    self.playShadow.layer.shadowRadius = 10;
    self.playShadow.layer.shadowOffset = CGSizeMake(0, 4);

    _play = [SCIcon iconButtonWithSymbol:@"play.fill"
                               pointSize:20
                                  weight:UIImageSymbolWeightBold
                               tintColor:SCColor.deepBackground
                      accessibilityLabel:@"Play"];
    self.play.backgroundColor = UIColor.whiteColor;
    self.play.layer.cornerRadius = 26;
    [self.playShadow addSubview:self.play];

    self.translation = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *transConfig = [UIButtonConfiguration plainButtonConfiguration];
    transConfig.title = @"Translation";
    transConfig.image = [SCIcon symbolNamed:@"character.bubble" pointSize:13 weight:UIImageSymbolWeightSemibold];
    transConfig.imagePadding = 6;
    transConfig.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    transConfig.contentInsets = NSDirectionalEdgeInsetsMake(8, 14, 8, 14);
    transConfig.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *attrs = incoming.mutableCopy;
        attrs[NSFontAttributeName] = [SCTypography scaledFontOfSize:12 weight:UIFontWeightSemibold];
        return attrs;
    };
    self.translation.configuration = transConfig;
    self.translation.accessibilityLabel = @"Show or hide translations";
    [self.translation addTarget:self action:@selector(toggleTranslation) forControlEvents:UIControlEventTouchUpInside];

    [self.dockBlur.contentView addSubview:_progress];
    [self.dockBlur.contentView addSubview:self.playShadow];
    [self.dockBlur.contentView addSubview:self.translation];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.miniArtwork mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(40, 40));
    }];
    for (UIButton *button in @[ self.share, self.back ]) {
        [button mas_makeConstraints:^(MASConstraintMaker *make) {
            make.size.mas_equalTo(CGSizeMake(36, 36));
        }];
    }
    [self.top mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.mas_safeAreaLayoutGuideTop).offset(SCSpacingXS);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft).offset(SCSpacingLG);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight).offset(-SCSpacingLG);
    }];
    [self.dockBlur mas_makeConstraints:^(MASConstraintMaker *make) {
        make.bottom.equalTo(self.mas_safeAreaLayoutGuideBottom).offset(-SCSpacingSM);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft).offset(SCSpacingMD);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight).offset(-SCSpacingMD);
    }];
    [self.progress mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.dockBlur.contentView).offset(SCSpacingSM);
        make.leading.equalTo(self.dockBlur.contentView).offset(SCSpacingMD);
        make.trailing.equalTo(self.dockBlur.contentView).offset(-SCSpacingMD);
    }];
    [self.playShadow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.progress.mas_bottom).offset(SCSpacingSM);
        make.centerX.equalTo(self.dockBlur.contentView);
        make.size.mas_equalTo(CGSizeMake(52, 52));
        make.bottom.equalTo(self.dockBlur.contentView).offset(-SCSpacingSM);
    }];
    [self.play mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.playShadow);
    }];
    [self.translation mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.dockBlur.contentView).offset(-SCSpacingMD);
        make.centerY.equalTo(self.playShadow);
        make.leading.greaterThanOrEqualTo(self.playShadow.mas_trailing).offset(SCSpacingXS);
    }];
    [self.tableContainer mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.top.mas_bottom).offset(SCSpacingXS);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight);
        make.bottom.equalTo(self.dockBlur.mas_top).offset(-SCSpacingXS);
    }];
    [self.table mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.tableContainer);
    }];
    [self.stateView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.tableContainer);
    }];
    [self.resume mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self);
        make.bottom.equalTo(self.dockBlur.mas_top).offset(-SCSpacingSM);
    }];
}

#pragma mark - Actions

- (void)toggleTranslation {
    [SCAnimation selectionChanged];
    self.translated = !self.translated;
    [self updateTranslationButtonAppearance];
    [self.table reloadData];
    if (self.follows) {
        [self scrollToCurrent];
    }
}

- (void)resumeFollowing {
    [SCAnimation impactLight];
    self.follows = YES;
    self.resume.hidden = YES;
    [self scrollToCurrent];
}

#pragma mark - Delegate / DataSource

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return self.model.lines.count;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    SCLyricsLineCell *cell = [table dequeueReusableCellWithIdentifier:NSStringFromClass(SCLyricsLineCell.class)
                                                         forIndexPath:path];
    [self configureCell:cell row:path.row animated:NO];
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    if (self.model.kind != SCLyricsTimed) {
        return;
    }
    [SCAnimation impactLight];
    NSInteger old = self.current;
    self.follows = YES;
    self.resume.hidden = YES;
    if (self.seekLine) {
        self.seekLine(self.model.lines[path.row].startTime);
    }
    if (old == self.current) {
        [self scrollToCurrent];
    }
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)view {
    if (self.model.kind == SCLyricsTimed) {
        self.follows = NO;
        self.resume.hidden = NO;
    }
}

#pragma mark - Private Methods

- (void)scrollToCurrent {
    if (self.current == NSNotFound || self.current < 0 || self.current >= (NSInteger)self.model.lines.count) {
        [self.table setContentOffset:CGPointZero animated:NO];
        return;
    }
    [self.table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:self.current inSection:0]
                      atScrollPosition:UITableViewScrollPositionMiddle
                              animated:![SCAnimation reduceMotionEnabled] && !self.progress.slider.isTracking &&
                                       self.window != nil];
}

- (void)configureCell:(SCLyricsLineCell *)cell row:(NSInteger)row animated:(BOOL)animated {
    SCLyricLine *line = self.model.lines[row];
    SCLyricLineState state = SCLyricLineStatePlain;
    if (self.model.kind == SCLyricsTimed) {
        if (row == self.current) {
            state = SCLyricLineStateCurrent;
        } else if (self.current != NSNotFound && row < self.current) {
            state = SCLyricLineStatePast;
        } else {
            state = SCLyricLineStateUpcoming;
        }
    }
    [cell configureWithLine:line showTranslation:self.translated state:state animated:animated];
}

- (void)updateTranslationButtonAppearance {
    UIButtonConfiguration *config = self.translation.configuration;
    if (self.translated) {
        config.baseForegroundColor = SCColor.primaryGreen;
        config.background.backgroundColor = [SCColor.primaryGreen colorWithAlphaComponent:0.16];
        config.background.strokeColor = [SCColor.primaryGreen colorWithAlphaComponent:0.45];
        config.background.strokeWidth = 0.75;
    } else {
        config.baseForegroundColor = SCColor.textSecondary;
        config.background.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
        config.background.strokeColor = SCColor.hairline;
        config.background.strokeWidth = 0.5;
    }
    self.translation.configuration = config;
    self.translation.accessibilityValue = self.translated ? @"On" : @"Off";
}

- (void)updateAmbientGradientFromImage:(UIImage *)image cacheKey:(NSString *)cacheKey {
    NSUInteger token = ++self.ambientToken;
    __weak typeof(self) weakSelf = self;
    [SCGradient extractAmbientColorFromImage:image
                                    cacheKey:cacheKey
                                  completion:^(UIColor *color) {
                                      __strong typeof(weakSelf) self = weakSelf;
                                      if (!self || self.ambientToken != token) {
                                          return;
                                      }
                                      [SCGradient applyThreeStopAmbientGradientToLayer:(CAGradientLayer *)self.layer
                                                                              topColor:color
                                                                           bottomColor:SCColor.deepBackground
                                                                              animated:YES];
                                  }];
}

@end
