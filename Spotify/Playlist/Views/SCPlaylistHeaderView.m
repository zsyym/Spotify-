#import "SCPlaylistHeaderView.h"
#import "SCAlbum.h"
#import "SCArtworkImageView.h"
#import "SCMusicStyle.h"

@interface SCPlaylistHeaderView ()

@property (nonatomic, strong) UIView *artworkShadow;
@property (nonatomic, strong) SCArtworkImageView *artwork;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *descriptionLabel;
@property (nonatomic, strong) UIView *creatorBadge;
@property (nonatomic, strong) UILabel *creatorInitial;
@property (nonatomic, strong) SCArtworkImageView *creatorAvatar;
@property (nonatomic, strong) UILabel *creatorLabel;
@property (nonatomic, strong) UILabel *metaDotLabel;
@property (nonatomic, strong) UILabel *summaryLabel;
@property (nonatomic, strong) UIStackView *metaRow;
@property (nonatomic, strong) UIButton *saveButton;
@property (nonatomic, strong) UIButton *downloadButton;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, strong) UIButton *shuffleButton;
@property (nonatomic, strong) UIView *shuffleDot;
@property (nonatomic, strong) UIView *playShadow;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, assign) CGFloat topInset;

@end

@implementation SCPlaylistHeaderView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _topInset = 98.0;
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.artworkShadow.layer.shadowPath =
        [UIBezierPath bezierPathWithRoundedRect:self.artworkShadow.bounds cornerRadius:SCCornerRadiusLG].CGPath;
    self.playShadow.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:self.playShadow.bounds].CGPath;
    [CATransaction commit];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.artwork cancelArtworkLoad];
    [self.creatorAvatar cancelArtworkLoad];
    self.artworkShadow.transform = CGAffineTransformIdentity;
    self.artworkShadow.alpha = 1.0;
}

#pragma mark - Public Methods

- (void)configureWithModel:(SCPlaylistDetailModel *)model shuffleEnabled:(BOOL)shuffleEnabled {
    [self configureWithModel:model shuffleEnabled:shuffleEnabled playing:NO];
}

- (void)configureWithModel:(SCPlaylistDetailModel *)model shuffleEnabled:(BOOL)shuffleEnabled playing:(BOOL)playing {
    SCPlaylist *playlist = model.playlist;
    NSString *cacheKey = playlist.artworkURL.absoluteString ?: (playlist.artworkName ?: playlist.identifier);
    __weak typeof(self) weakSelf = self;
    [self.artwork showURL:playlist.artworkURL
          placeholderName:playlist.artworkName
               completion:^(UIImage *image) {
                   if (weakSelf.artworkLoaded) {
                       weakSelf.artworkLoaded(image, cacheKey);
                   }
               }];

    self.titleLabel.text = playlist.title;
    self.descriptionLabel.text = playlist.subtitle;
    self.descriptionLabel.hidden = playlist.subtitle.length == 0;

    NSString *creator = playlist.creatorName.length ? playlist.creatorName : @"Creator unavailable";
    self.creatorLabel.text = creator;
    [self.creatorAvatar showURL:playlist.creatorAvatarURL placeholderName:nil];
    self.creatorAvatar.hidden = playlist.creatorAvatarURL == nil;
    NSRange firstCharRange = [creator rangeOfComposedCharacterSequenceAtIndex:0];
    self.creatorInitial.text = [creator substringWithRange:firstCharRange].uppercaseString;

    self.summaryLabel.text = model.trackSummary;
    BOOL hasSummary = model.trackSummary.length > 0;
    self.metaDotLabel.hidden = !hasSummary;
    self.summaryLabel.hidden = !hasSummary;

    [self showSaved:playlist.isSaved shuffleEnabled:shuffleEnabled playing:playing];
    if (!playing && playlist.remote &&
        (!playlist.trackCount || model.tracks.count < playlist.trackCount.unsignedIntegerValue))
        self.playButton.accessibilityLabel = @"Play loaded tracks";
}

- (void)showSaved:(BOOL)saved shuffleEnabled:(BOOL)shuffleEnabled {
    [self showSaved:saved shuffleEnabled:shuffleEnabled playing:NO];
}

- (void)showSaved:(BOOL)saved shuffleEnabled:(BOOL)shuffleEnabled playing:(BOOL)playing {
    UIButtonConfiguration *saveConfig = self.saveButton.configuration;
    saveConfig.image =
        [SCIcon symbolNamed:(saved ? @"checkmark" : @"plus") pointSize:16 weight:UIImageSymbolWeightSemibold];
    saveConfig.baseForegroundColor = saved ? SCColor.primaryGreen : SCColor.textPrimary;
    saveConfig.background.backgroundColor =
        saved ? [SCColor.primaryGreen colorWithAlphaComponent:0.16] : [UIColor colorWithWhite:1.0 alpha:0.08];
    saveConfig.background.strokeColor = saved ? [SCColor.primaryGreen colorWithAlphaComponent:0.40] : SCColor.hairline;
    self.saveButton.configuration = saveConfig;
    self.saveButton.selected = saved;
    self.saveButton.accessibilityLabel = saved ? @"Remove from saved playlists" : @"Save playlist";

    self.shuffleButton.selected = shuffleEnabled;
    self.shuffleButton.tintColor = shuffleEnabled ? SCColor.primaryGreen : SCColor.textSecondary;
    self.shuffleDot.hidden = !shuffleEnabled;

    [SCIcon setSymbol:(playing ? @"pause.fill" : @"play.fill")
                  onButton:self.playButton
        accessibilityLabel:(playing ? @"Pause playlist" : @"Play playlist")animated:YES];
}

- (void)updateTopInset:(CGFloat)topInset {
    CGFloat clamped = MAX(56.0, topInset);
    if (fabs(clamped - self.topInset) < 0.5) {
        return;
    }
    self.topInset = clamped;
    [self.artworkShadow mas_updateConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self).offset(self.topInset + SCSpacingSM);
    }];
}

- (void)applyScrollOffset:(CGFloat)offsetY {
    if ([SCAnimation reduceMotionEnabled]) {
        return;
    }
    CGFloat clamped = MAX(0.0, offsetY);
    CGFloat progress = MIN(1.0, clamped / 240.0);
    CGFloat scale = 1.0 - progress * 0.14;
    self.artworkShadow.transform = CGAffineTransformMakeScale(scale, scale);
    self.artworkShadow.alpha = 1.0 - progress * 0.72;
}

- (CGFloat)titleBottomInView:(UIView *)view {
    return CGRectGetMaxY([self.titleLabel convertRect:self.titleLabel.bounds toView:view]);
}

#pragma mark - UI Setup

- (void)setupUI {
    self.artworkShadow = [UIView new];
    self.artworkShadow.layer.shadowColor = UIColor.blackColor.CGColor;
    self.artworkShadow.layer.shadowOpacity = 0.50;
    self.artworkShadow.layer.shadowRadius = 22;
    self.artworkShadow.layer.shadowOffset = CGSizeMake(0, 14);

    self.artwork = [SCArtworkImageView new];
    self.artwork.thumbnailSide = 280;
    self.artwork.contentMode = UIViewContentModeScaleAspectFill;
    self.artwork.clipsToBounds = YES;
    self.artwork.layer.cornerRadius = SCCornerRadiusLG;
    self.artwork.layer.borderWidth = 0.5;
    self.artwork.layer.borderColor = SCColor.glassBorder.CGColor;
    [self.artworkShadow addSubview:self.artwork];
    [self addSubview:self.artworkShadow];

    self.titleLabel = [SCTypography labelWithFont:SCTypography.detailTitle color:SCColor.textPrimary lines:2];
    self.titleLabel.accessibilityTraits |= UIAccessibilityTraitHeader;

    self.descriptionLabel = [SCTypography labelWithFont:SCTypography.body color:SCColor.textSecondary lines:3];

    self.creatorBadge = [UIView new];
    self.creatorBadge.backgroundColor = SCColor.surfaceElevated;
    self.creatorBadge.layer.cornerRadius = 11;
    self.creatorBadge.layer.borderWidth = 0.5;
    self.creatorBadge.layer.borderColor = SCColor.hairline.CGColor;

    self.creatorInitial = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:11 weight:UIFontWeightBold]
                                                color:SCColor.textPrimary
                                                lines:1];
    self.creatorInitial.textAlignment = NSTextAlignmentCenter;
    [self.creatorBadge addSubview:self.creatorInitial];
    self.creatorAvatar = [SCArtworkImageView new];
    self.creatorAvatar.layer.cornerRadius = 12;
    self.creatorAvatar.clipsToBounds = YES;
    [self.creatorBadge addSubview:self.creatorAvatar];

    self.creatorLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:13 weight:UIFontWeightSemibold]
                                              color:SCColor.textPrimary
                                              lines:1];
    [self.creatorLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh
                                                       forAxis:UILayoutConstraintAxisHorizontal];

    self.metaDotLabel = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textTertiary lines:1];
    self.metaDotLabel.text = @"·";

    self.summaryLabel = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:1];
    [self.summaryLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                       forAxis:UILayoutConstraintAxisHorizontal];

    self.metaRow = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.creatorBadge,
        self.creatorLabel,
        self.metaDotLabel,
        self.summaryLabel,
        [UIView new]
    ]];
    self.metaRow.alignment = UIStackViewAlignmentCenter;
    self.metaRow.spacing = 6;
    [self.metaRow setCustomSpacing:8 afterView:self.creatorBadge];

    for (UIView *view in @[ self.titleLabel, self.descriptionLabel, self.metaRow ]) {
        [self addSubview:view];
    }

    self.saveButton = [self circleActionButtonWithSymbol:@"plus" label:@"Save playlist" action:SCPlaylistActionSave];
    self.downloadButton = [self circleActionButtonWithSymbol:@"arrow.down"
                                                       label:@"Download playlist"
                                                      action:SCPlaylistActionDownload];
    self.moreButton = [self circleActionButtonWithSymbol:@"ellipsis"
                                                   label:@"More playlist options"
                                                  action:SCPlaylistActionMore];

    self.shuffleButton = [SCIcon iconButtonWithSymbol:@"shuffle"
                                            pointSize:19
                                               weight:UIImageSymbolWeightMedium
                                            tintColor:SCColor.textSecondary
                                   accessibilityLabel:@"Shuffle"];
    __weak typeof(self) weakSelf = self;
    [self.shuffleButton addAction:[UIAction actionWithHandler:^(UIAction *sender) {
                            [SCAnimation selectionChanged];
                            if (weakSelf.actionHandler) {
                                weakSelf.actionHandler(SCPlaylistActionShuffle);
                            }
                        }]
                 forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.shuffleButton];

    self.shuffleDot = [UIView new];
    self.shuffleDot.backgroundColor = SCColor.primaryGreen;
    self.shuffleDot.layer.cornerRadius = 2;
    self.shuffleDot.hidden = YES;
    [self addSubview:self.shuffleDot];

    self.playShadow = [UIView new];
    self.playShadow.layer.shadowColor = SCColor.primaryGreen.CGColor;
    self.playShadow.layer.shadowOpacity = 0.34;
    self.playShadow.layer.shadowRadius = 14;
    self.playShadow.layer.shadowOffset = CGSizeMake(0, 6);
    [self addSubview:self.playShadow];

    self.playButton = [SCIcon iconButtonWithSymbol:@"play.fill"
                                         pointSize:22
                                            weight:UIImageSymbolWeightBold
                                         tintColor:SCColor.deepBackground
                                accessibilityLabel:@"Play playlist"];
    self.playButton.backgroundColor = SCColor.primaryGreen;
    self.playButton.layer.cornerRadius = 27;
    [self.playButton addAction:[UIAction actionWithHandler:^(UIAction *sender) {
                         [SCAnimation impactMedium];
                         [SCAnimation animatePopOnView:weakSelf.playButton];
                         if (weakSelf.actionHandler) {
                             weakSelf.actionHandler(SCPlaylistActionPlay);
                         }
                     }]
              forControlEvents:UIControlEventTouchUpInside];
    [self.playShadow addSubview:self.playButton];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.creatorAvatar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.creatorBadge);
    }];
    [self.artworkShadow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self).offset(self.topInset + SCSpacingSM);
        make.centerX.equalTo(self);
        make.width.lessThanOrEqualTo(self.mas_width).multipliedBy(0.60);
        make.width.mas_equalTo(230).priorityHigh();
        make.height.equalTo(self.artworkShadow.mas_width);
    }];
    [self.artwork mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.artworkShadow);
    }];
    [self.titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.artworkShadow.mas_bottom).offset(SCSpacingXL);
        make.leading.equalTo(self).offset(SCSpacingLG);
        make.trailing.equalTo(self).offset(-SCSpacingLG);
    }];
    [self.descriptionLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.titleLabel.mas_bottom).offset(SCSpacingXS);
        make.leading.trailing.equalTo(self.titleLabel);
    }];
    [self.creatorBadge mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(22, 22));
    }];
    [self.creatorInitial mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.creatorBadge);
    }];
    [self.metaRow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.descriptionLabel.mas_bottom).offset(SCSpacingSM);
        make.leading.trailing.equalTo(self.titleLabel);
    }];
    [self.playShadow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.metaRow.mas_bottom).offset(SCSpacingMD);
        make.trailing.equalTo(self.titleLabel);
        make.size.mas_equalTo(CGSizeMake(54, 54));
        make.bottom.equalTo(self).offset(-SCSpacingMD);
    }];
    [self.playButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.playShadow);
    }];
    [self.shuffleButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.playShadow.mas_leading).offset(-SCSpacingSM);
        make.centerY.equalTo(self.playShadow);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [self.shuffleDot mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.shuffleButton);
        make.top.equalTo(self.shuffleButton.mas_bottom).offset(-6);
        make.size.mas_equalTo(CGSizeMake(4, 4));
    }];
    [self.saveButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.titleLabel);
        make.centerY.equalTo(self.playShadow);
        make.size.mas_equalTo(CGSizeMake(40, 40));
    }];
    [self.downloadButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.saveButton.mas_trailing).offset(SCSpacingSM);
        make.centerY.equalTo(self.playShadow);
        make.size.mas_equalTo(CGSizeMake(40, 40));
    }];
    [self.moreButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.downloadButton.mas_trailing).offset(SCSpacingSM);
        make.centerY.equalTo(self.playShadow);
        make.size.mas_equalTo(CGSizeMake(40, 40));
    }];
}

#pragma mark - Private Methods

- (UIButton *)circleActionButtonWithSymbol:(NSString *)symbol label:(NSString *)label action:(SCPlaylistAction)action {
    UIButton *button = [SCIcon glassCircleButtonWithSymbol:symbol pointSize:16 accessibilityLabel:label];
    __weak typeof(self) weakSelf = self;
    [button addAction:[UIAction actionWithHandler:^(UIAction *sender) {
                [SCAnimation impactLight];
                if (action == SCPlaylistActionSave) {
                    [SCAnimation animatePopOnView:button];
                }
                if (weakSelf.actionHandler) {
                    weakSelf.actionHandler(action);
                }
            }]
        forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:button];
    return button;
}

@end
