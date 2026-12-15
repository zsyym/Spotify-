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
@property (nonatomic, strong) UIButton *translation;
@property (nonatomic, strong) UIView *playShadow;
@property (nonatomic, strong) SCLyricsModel *model;
@property (nonatomic, assign) NSInteger current;
@property (nonatomic, assign) CGFloat currentProgress;
@property (nonatomic, assign) BOOL follows;
@property (nonatomic, assign) BOOL translated;
@property (nonatomic, assign) NSUInteger ambientToken;
@property (nonatomic, assign) NSUInteger followGeneration;
@property (nonatomic, assign) int64_t timeMs;
@property (nonatomic, assign) BOOL romanized;
@property (nonatomic, strong) UIButton *romanization;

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
        [NSNotificationCenter.defaultCenter addObserver:self
                                               selector:@selector(suspendFollowing)
                                                   name:UIApplicationWillResignActiveNotification
                                                 object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self
                                               selector:@selector(contentSizeChanged:)
                                                   name:UIContentSizeCategoryDidChangeNotification
                                                 object:nil];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.fadeMask.frame = self.tableContainer.bounds;
    CGFloat inset = MAX(36, self.table.bounds.size.height * 0.42);
    UIEdgeInsets desired = UIEdgeInsetsMake(inset, 0, inset, 0);
    if (!UIEdgeInsetsEqualToEdgeInsets(self.table.contentInset, desired))
        self.table.contentInset = desired;
    self.playShadow.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:self.playShadow.bounds].CGPath;
    [CATransaction commit];
}

#pragma mark - Public Methods

- (void)beginTrack:(nullable SCPlaybackTrack *)track {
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
        [self.stateView showLoadingWithMessage:@"正在加载歌词…"];
    } else {
        [self.stateView showEmptyWithSymbol:@"quote.bubble" title:@"暂无歌词" subtitle:@"当前歌曲暂无可用歌词。"];
    }
}

- (void)display:(nullable SCLyricsModel *)model {
    [self suspendFollowing];
    self.model = model;
    self.current = NSNotFound;
    self.currentProgress = 0.0;
    self.follows = YES;
    self.translated = model.hasTranslation;
    self.translation.hidden = !model.hasTranslation;
    self.romanization.hidden = !model.hasRomanization;
    [self updateTranslationButtonAppearance];
    self.resume.hidden = YES;

    if (model.lines.count > 0) {
        [self.stateView clear];
    } else if (model != nil) {
        if (model.kind == SCLyricsRequestFailed) {
            __weak typeof(self) weakSelf = self;
            self.stateView.actionHandler = ^{
                if (weakSelf.retry)
                    weakSelf.retry();
            };
            [self.stateView showErrorWithTitle:model.statusMessage subtitle:nil actionTitle:@"重试"];
        } else {
            [self.stateView showEmptyWithSymbol:@"quote.bubble" title:model.statusMessage subtitle:@""];
        }
    }
    [self.table setContentOffset:CGPointZero animated:NO];
    [self.table reloadData];
}

- (void)highlight:(NSInteger)index progress:(CGFloat)progress {
    CGFloat clamped = MAX(0.0, MIN(1.0, progress));
    if (index == self.current) {
        self.currentProgress = clamped;
        if (index != NSNotFound && index >= 0 && index < (NSInteger)self.model.lines.count) {
            SCLyricsLineCell *cell =
                (SCLyricsLineCell *)[self.table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:index inSection:0]];
            if ([cell isKindOfClass:SCLyricsLineCell.class]) {
                [cell updateKaraokeProgress:clamped];
            }
        }
        return;
    }
    self.current = index;
    self.currentProgress = clamped;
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

- (void)updateTimeMs:(int64_t)time {
    self.timeMs = time;
    if (self.current == NSNotFound)
        return;
    SCLyricsLineCell *cell = [self.table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:self.current inSection:0]];
    [cell updateTimeMs:time];
}

- (void)suspendFollowing {
    self.followGeneration++;
    [self.table.layer removeAllAnimations];
    [self.table setContentOffset:self.table.contentOffset animated:NO];
}

- (void)renderPlayback:(SCPlaybackSnapshot *)state {
    [SCIcon setSymbol:(state.wantsPlayback ? @"pause.fill" : @"play.fill")
                  onButton:self.play
        accessibilityLabel:(state.wantsPlayback ? @"Pause" : @"Play")animated:YES];
}

#pragma mark - UI Setup

- (void)setupUI {
    [SCGradient applyThreeStopAmbientGradientToLayer:(CAGradientLayer *)self.layer
                                            topColor:[SCGradient defaultAmbientColor]
                                         bottomColor:SCColor.deepBackground
                                            animated:NO];

    self.miniArtwork = [SCArtworkImageView new];
    self.miniArtwork.thumbnailSide = 88;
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

    self.translation = [SCIcon glassCircleButtonWithSymbol:@"character.bubble"
                                                 pointSize:14
                                        accessibilityLabel:@"Show or hide translations"];
    self.translation.hidden = YES;
    [self.translation addTarget:self action:@selector(toggleTranslation) forControlEvents:UIControlEventTouchUpInside];

    _share = [SCIcon glassCircleButtonWithSymbol:@"square.and.arrow.up" pointSize:14 accessibilityLabel:@"Share track"];
    _back = [SCIcon glassCircleButtonWithSymbol:@"chevron.down" pointSize:14 accessibilityLabel:@"Close lyrics"];

    self.romanization = [SCIcon glassCircleButtonWithSymbol:@"a.circle" pointSize:14 accessibilityLabel:@"显示罗马音"];
    self.romanization.hidden = YES;
    [self.romanization addTarget:self
                          action:@selector(toggleRomanization)
                forControlEvents:UIControlEventTouchUpInside];
    self.top = [[UIStackView alloc]
        initWithArrangedSubviews:@[ self.miniArtwork, titles, self.translation, self.romanization, _share, _back ]];
    self.top.alignment = UIStackViewAlignmentCenter;
    self.top.spacing = SCSpacingSM;
    [self.top setCustomSpacing:SCSpacingXS afterView:self.translation];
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
    self.table.contentInset = UIEdgeInsetsMake(36, 0, 56, 0);
    [self.table registerClass:SCLyricsLineCell.class forCellReuseIdentifier:NSStringFromClass(SCLyricsLineCell.class)];
    [self.tableContainer addSubview:self.table];

    self.stateView = [SCStateView new];
    [self addSubview:self.stateView];

    self.resume = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *resumeConfig = [UIButtonConfiguration plainButtonConfiguration];
    resumeConfig.title = @"回到当前歌词";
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

    self.playShadow = [UIView new];
    self.playShadow.layer.shadowColor = SCColor.primaryGreen.CGColor;
    self.playShadow.layer.shadowOpacity = 0.36;
    self.playShadow.layer.shadowRadius = 14;
    self.playShadow.layer.shadowOffset = CGSizeMake(0, 6);
    [self addSubview:self.playShadow];

    _play = [SCIcon iconButtonWithSymbol:@"play.fill"
                               pointSize:22
                                  weight:UIImageSymbolWeightBold
                               tintColor:SCColor.deepBackground
                      accessibilityLabel:@"Play"];
    self.play.backgroundColor = SCColor.primaryGreen;
    self.play.layer.cornerRadius = 29;
    [self.play addTarget:self action:@selector(playPressDown) forControlEvents:UIControlEventTouchDown];
    [self.play addTarget:self
                  action:@selector(playPressUp)
        forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [self.playShadow addSubview:self.play];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.miniArtwork mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(40, 40));
    }];
    for (UIButton *button in @[ self.translation, self.romanization, self.share, self.back ]) {
        [button mas_makeConstraints:^(MASConstraintMaker *make) {
            make.size.mas_equalTo(CGSizeMake(36, 36));
        }];
    }
    [self.top mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.mas_safeAreaLayoutGuideTop).offset(SCSpacingXS);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft).offset(SCSpacingLG);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight).offset(-SCSpacingLG);
    }];
    [self.playShadow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self);
        make.bottom.equalTo(self.mas_safeAreaLayoutGuideBottom).offset(-SCSpacingLG);
        make.size.mas_equalTo(CGSizeMake(58, 58));
    }];
    [self.play mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.playShadow);
    }];
    [self.tableContainer mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.top.mas_bottom).offset(SCSpacingXS);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight);
        make.bottom.equalTo(self.playShadow.mas_top).offset(-SCSpacingMD);
    }];
    [self.table mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.tableContainer);
    }];
    [self.stateView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.tableContainer);
    }];
    [self.resume mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self);
        make.bottom.equalTo(self.playShadow.mas_top).offset(-SCSpacingSM);
    }];
}

#pragma mark - Actions

- (void)contentSizeChanged:(NSNotification *)note {
    [self.table reloadData];
    if (self.follows)
        [self scrollToCurrent];
}

- (void)playPressDown {
    [SCAnimation animatePressOnView:self.playShadow pressed:YES];
}

- (void)playPressUp {
    [SCAnimation animatePressOnView:self.playShadow pressed:NO];
}

- (void)toggleTranslation {
    [SCAnimation selectionChanged];
    self.translated = !self.translated;
    [self updateTranslationButtonAppearance];
    [self.table reloadData];
    if (self.follows) {
        [self scrollToCurrent];
    }
}

- (void)toggleRomanization {
    self.romanized = !self.romanized;
    self.romanization.tintColor = self.romanized ? SCColor.primaryGreen : SCColor.textPrimary;
    [self.table reloadData];
    if (self.follows)
        [self scrollToCurrent];
}

- (void)resumeFollowing {
    [self suspendFollowing];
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
    [self suspendFollowing];
    [SCAnimation impactLight];
    self.follows = YES;
    self.resume.hidden = YES;
    if (self.seekLine && self.seekLine(self.model.lines[path.row].startTime)) {
        [self scrollToCurrent];
    }
    // 最终高亮由 Seek 完成后的真实快照决定。
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)view {
    [self suspendFollowing];
    if (self.model.kind == SCLyricsTimed) {
        self.follows = NO;
        self.resume.hidden = NO;
    }
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (!decelerate)
        [self scheduleFollowing];
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    [self scheduleFollowing];
}

- (void)scheduleFollowing {
    NSUInteger generation = ++self.followGeneration;
    SCLyricsModel *document = self.model;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) self = weakSelf;
        if (!self || !self.window || self.followGeneration != generation || self.model != document ||
            self.table.dragging || self.table.decelerating ||
            UIApplication.sharedApplication.applicationState != UIApplicationStateActive)
            return;
        [self resumeFollowing];
    });
}

#pragma mark - Private Methods

- (void)scrollToCurrent {
    if (self.current == NSNotFound || self.current < 0 || self.current >= (NSInteger)self.model.lines.count) {
        return;
    }
    [self.table layoutIfNeeded];
    CGRect target = [self.table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:self.current inSection:0]];
    BOOL nearby = fabs(CGRectGetMidY(target) - self.table.contentOffset.y - self.table.bounds.size.height / 2) <
                  self.table.bounds.size.height;
    [self.table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:self.current inSection:0]
                      atScrollPosition:UITableViewScrollPositionMiddle
                              animated:nearby && ![SCAnimation reduceMotionEnabled] && self.window != nil];
}

- (void)configureCell:(SCLyricsLineCell *)cell row:(NSInteger)row animated:(BOOL)animated {
    SCLyricLine *line = self.model.lines[row];
    SCLyricLineState state = SCLyricLineStatePlain;
    CGFloat progress = 0.0;
    if (self.model.kind == SCLyricsTimed) {
        if (row == self.current) {
            state = SCLyricLineStateCurrent;
            progress = self.currentProgress;
        } else if (self.current != NSNotFound && row < self.current) {
            state = SCLyricLineStatePast;
        } else {
            state = SCLyricLineStateUpcoming;
        }
    }
    if (self.romanized && line.romanization.length) {
        NSString *auxiliary = self.translated && line.translatedText.length
                                  ? [line.translatedText stringByAppendingFormat:@"\n%@", line.romanization]
                                  : line.romanization;
        line = [[SCLyricLine alloc] initWithStart:line.startTimeMs
                                              end:line.endTimeMs
                                             text:line.text
                                      translation:auxiliary
                                     romanization:line.romanization
                                            words:line.words];
    }
    [cell configureWithLine:line
            showTranslation:(self.translated || self.romanized)
                      state:state
                   progress:progress
                   animated:animated];
    [cell updateTimeMs:self.timeMs];
}

- (void)updateTranslationButtonAppearance {
    self.translation.tintColor = self.translated ? SCColor.primaryGreen : SCColor.textPrimary;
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
