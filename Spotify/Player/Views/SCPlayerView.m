#import "SCPlayerView.h"
#import "SCArtworkImageView.h"
#import "SCPlayerStyle.h"

@interface SCPlayerView ()

@property (nonatomic, strong) UIView *grabber;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *body;
@property (nonatomic, strong) UILabel *sourceCaption;
@property (nonatomic, strong) UILabel *sourceLabel;
@property (nonatomic, strong) UIView *artworkShadow;
@property (nonatomic, strong) SCArtworkImageView *artwork;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UILabel *lyricPreviewLabel;
@property (nonatomic, strong) UIImageView *lyricChevron;
@property (nonatomic, copy) NSString *currentTrackID;
@property (nonatomic, assign) BOOL lastPlaying;
@property (nonatomic, assign) BOOL hasRenderedPlayback;
@property (nonatomic, copy) NSString *artworkKey;
@property (nonatomic, assign) NSUInteger ambientToken;

@end

@implementation SCPlayerView

#pragma mark - Lifecycle

+ (Class)layerClass {
    return CAGradientLayer.class;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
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
        [UIBezierPath bezierPathWithRoundedRect:self.artworkShadow.bounds cornerRadius:SCCornerRadiusXL].CGPath;
    [CATransaction commit];
}

#pragma mark - Public Methods

- (void)render:(SCPlaybackSnapshot *)state {
    SCPlaybackTrack *track = state.track;
    BOOL trackChanged = ![self.currentTrackID isEqualToString:track.identifier];
    self.currentTrackID = track.identifier;

    NSString *cacheKey = track.artworkURL.absoluteString ?: (track.artworkName ?: track.identifier);
    if (trackChanged || ![self.artworkKey isEqual:cacheKey]) {
        [self updateAmbientGradientFromImage:nil cacheKey:nil];
        self.artworkKey = cacheKey;
        __weak typeof(self) weakSelf = self;
        [self.artwork showURL:track.artworkURL
              placeholderName:track.artworkName
                   completion:^(UIImage *image) {
                       [weakSelf updateAmbientGradientFromImage:image cacheKey:cacheKey];
                   }];
    }

    if (trackChanged && self.hasRenderedPlayback) {
        [SCAnimation crossDissolveView:self.titleLabel
                              duration:0.22
                               updates:^{
                                   self.titleLabel.text = track.title;
                               }];
        [SCAnimation crossDissolveView:self.artistLabel
                              duration:0.22
                               updates:^{
                                   self.artistLabel.text = track.artistName ?: track.subtitle;
                               }];
    } else {
        self.titleLabel.text = track.title;
        self.artistLabel.text = track.artistName ?: track.subtitle;
    }

    self.sourceLabel.text = state.statusMessage ?: (state.source.length ? state.source : @"Now Playing");
    [SCIcon setSymbol:(state.favorite ? @"checkmark.circle.fill" : @"plus.circle")
                  onButton:self.favoriteButton
        accessibilityLabel:(state.favorite ? @"Remove favorite" : @"Save track")animated:YES];
    self.favoriteButton.tintColor = state.favorite ? SCColor.primaryGreen : SCColor.textPrimary;

    [self updateArtworkPlayingScale:state.playing animated:self.hasRenderedPlayback];
    self.hasRenderedPlayback = YES;
    self.lastPlaying = state.playing;

    [self.progressView render:state];
    [self.controlsView render:state];
}

- (void)renderAudioQuality:(SCPlaybackSnapshot *)resource {
    [self.progressView renderAudioQuality:resource];
}

- (void)renderLyricPreview:(NSString *)text active:(BOOL)active {
    NSString *display = text.length ? text : @"Lyrics unavailable";
    UIColor *targetColor = active ? [UIColor colorWithWhite:1.0 alpha:0.90] : [UIColor colorWithWhite:1.0 alpha:0.42];
    if ([self.lyricPreviewLabel.text isEqualToString:display] &&
        [self.lyricPreviewLabel.textColor isEqual:targetColor]) {
        return;
    }
    [SCAnimation crossDissolveView:self.lyricPreviewLabel
                          duration:0.20
                           updates:^{
                               self.lyricPreviewLabel.text = display;
                               self.lyricPreviewLabel.textColor = targetColor;
                           }];
    self.lyricChevron.tintColor = active ? [UIColor colorWithWhite:1.0 alpha:0.55] : SCColor.textMuted;
    self.lyricPreviewButton.accessibilityLabel = [NSString stringWithFormat:@"Lyrics: %@", display];
}

#pragma mark - UI Setup

- (void)setupUI {
    [SCGradient applyThreeStopAmbientGradientToLayer:(CAGradientLayer *)self.layer
                                            topColor:[SCGradient defaultAmbientColor]
                                         bottomColor:SCColor.deepBackground
                                            animated:NO];

    self.grabber = [UIView new];
    self.grabber.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.24];
    self.grabber.layer.cornerRadius = 2.0;

    _closeButton = [SCIcon glassCircleButtonWithSymbol:@"chevron.down" pointSize:15 accessibilityLabel:@"Close player"];
    _moreButton = [SCIcon glassCircleButtonWithSymbol:@"ellipsis" pointSize:15 accessibilityLabel:@"More options"];

    self.sourceCaption = [SCTypography labelWithFont:[UIFont systemFontOfSize:10 weight:UIFontWeightSemibold]
                                               color:SCColor.textTertiary
                                               lines:1];
    self.sourceCaption.attributedText = [[NSAttributedString alloc]
        initWithString:@"PLAYING FROM"
            attributes:@{
                NSFontAttributeName : [UIFont systemFontOfSize:10 weight:UIFontWeightSemibold],
                NSForegroundColorAttributeName : SCColor.textTertiary,
                NSKernAttributeName : @1.1
            }];
    self.sourceCaption.textAlignment = NSTextAlignmentCenter;

    self.sourceLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:14 weight:UIFontWeightSemibold]
                                             color:SCColor.textPrimary
                                             lines:1];
    self.sourceLabel.textAlignment = NSTextAlignmentCenter;

    self.scrollView = [UIScrollView new];
    self.scrollView.showsVerticalScrollIndicator = NO;
    self.body = [UIView new];

    self.artworkShadow = [UIView new];
    self.artworkShadow.layer.shadowColor = UIColor.blackColor.CGColor;
    self.artworkShadow.layer.shadowOpacity = 0.56;
    self.artworkShadow.layer.shadowRadius = 28;
    self.artworkShadow.layer.shadowOffset = CGSizeMake(0, 16);

    self.artwork = [SCArtworkImageView new];
    self.artwork.thumbnailSide = UIScreen.mainScreen.bounds.size.width;
    self.artwork.clipsToBounds = YES;
    self.artwork.layer.cornerRadius = SCCornerRadiusXL;
    self.artwork.layer.borderWidth = 0.5;
    self.artwork.layer.borderColor = SCColor.glassBorder.CGColor;
    self.artwork.contentMode = UIViewContentModeScaleAspectFill;
    [self.artworkShadow addSubview:self.artwork];

    self.titleLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:24
                                                                          weight:UIFontWeightBold
                                                                       textStyle:UIFontTextStyleTitle2]
                                            color:SCColor.textPrimary
                                            lines:2];
    self.artistLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:16 weight:UIFontWeightRegular]
                                             color:SCColor.textSecondary
                                             lines:1];

    _favoriteButton = [SCIcon iconButtonWithSymbol:@"plus.circle"
                                         pointSize:25
                                            weight:UIImageSymbolWeightMedium
                                         tintColor:SCColor.textPrimary
                                accessibilityLabel:@"Save track"];

    _lyricPreviewButton = [UIControl new];
    _lyricPreviewButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
    _lyricPreviewButton.layer.cornerRadius = SCCornerRadiusMD;
    _lyricPreviewButton.layer.borderWidth = 0.5;
    _lyricPreviewButton.layer.borderColor = SCColor.hairline.CGColor;
    _lyricPreviewButton.isAccessibilityElement = YES;
    _lyricPreviewButton.accessibilityTraits = UIAccessibilityTraitButton;
    _lyricPreviewButton.accessibilityHint = @"Opens full-screen synced lyrics";
    [_lyricPreviewButton addTarget:self action:@selector(lyricPressDown) forControlEvents:UIControlEventTouchDown];
    [_lyricPreviewButton
               addTarget:self
                  action:@selector(lyricPressUp)
        forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];

    self.lyricPreviewLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:14 weight:UIFontWeightMedium]
                                                   color:[UIColor colorWithWhite:1.0 alpha:0.42]
                                                   lines:1];
    self.lyricPreviewLabel.text = @"Loading lyrics…";
    self.lyricPreviewLabel.userInteractionEnabled = NO;

    self.lyricChevron = [[UIImageView alloc] initWithImage:[SCIcon symbolNamed:@"chevron.right"
                                                                     pointSize:11
                                                                        weight:UIImageSymbolWeightSemibold]];
    self.lyricChevron.tintColor = SCColor.textMuted;
    self.lyricChevron.contentMode = UIViewContentModeScaleAspectFit;
    self.lyricChevron.userInteractionEnabled = NO;
    [_lyricPreviewButton addSubview:self.lyricPreviewLabel];
    [_lyricPreviewButton addSubview:self.lyricChevron];

    _progressView = [SCPlayerProgressView new];
    _controlsView = [SCPlayerControlsView new];
    _deviceButton = [SCIcon iconButtonWithSymbol:@"airplayaudio"
                                       pointSize:19
                                          weight:UIImageSymbolWeightMedium
                                       tintColor:SCColor.textSecondary
                              accessibilityLabel:@"Audio output"];
    _shareButton = [SCIcon iconButtonWithSymbol:@"square.and.arrow.up"
                                      pointSize:18
                                         weight:UIImageSymbolWeightMedium
                                      tintColor:SCColor.textSecondary
                             accessibilityLabel:@"Share track"];
    _queueButton = [SCIcon iconButtonWithSymbol:@"list.bullet"
                                      pointSize:20
                                         weight:UIImageSymbolWeightMedium
                                      tintColor:SCColor.textSecondary
                             accessibilityLabel:@"Playback queue"];

    for (UIView *topView in
         @[ self.grabber, self.closeButton, self.sourceCaption, self.sourceLabel, self.moreButton, self.scrollView ]) {
        [self addSubview:topView];
    }
    [self.scrollView addSubview:self.body];
    for (UIView *content in @[
             self.artworkShadow,
             self.titleLabel,
             self.artistLabel,
             self.favoriteButton,
             self.lyricPreviewButton,
             self.progressView,
             self.controlsView,
             self.deviceButton,
             self.shareButton,
             self.queueButton
         ]) {
        [self.body addSubview:content];
    }
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.grabber mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.mas_safeAreaLayoutGuideTop).offset(4);
        make.centerX.equalTo(self);
        make.size.mas_equalTo(CGSizeMake(36, 4));
    }];
    [self.closeButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft).offset(SCSpacingLG);
        make.top.equalTo(self.grabber.mas_bottom).offset(10);
        make.size.mas_equalTo(CGSizeMake(36, 36));
    }];
    [self.moreButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight).offset(-SCSpacingLG);
        make.centerY.equalTo(self.closeButton);
        make.size.equalTo(self.closeButton);
    }];
    [self.sourceCaption mas_makeConstraints:^(MASConstraintMaker *make) {
        make.bottom.equalTo(self.closeButton.mas_centerY).offset(-1);
        make.leading.trailing.equalTo(self.sourceLabel);
    }];
    [self.sourceLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.sourceCaption.mas_bottom).offset(1);
        make.left.equalTo(self.closeButton.mas_right).offset(SCSpacingXS);
        make.right.equalTo(self.moreButton.mas_left).offset(-SCSpacingXS);
    }];
    [self.scrollView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.closeButton.mas_bottom).offset(4);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight);
        make.bottom.equalTo(self.mas_safeAreaLayoutGuideBottom);
    }];

    UILayoutGuide *content = self.scrollView.contentLayoutGuide;
    [self.body mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(SCGuideAttribute(content, NSLayoutAttributeTop));
        make.leading.equalTo(SCGuideAttribute(content, NSLayoutAttributeLeading));
        make.trailing.equalTo(SCGuideAttribute(content, NSLayoutAttributeTrailing));
        make.bottom.equalTo(SCGuideAttribute(content, NSLayoutAttributeBottom));
        make.height.greaterThanOrEqualTo(self.scrollView.mas_height);
        make.width.equalTo(SCGuideAttribute(self.scrollView.frameLayoutGuide, NSLayoutAttributeWidth));
    }];
    [self.artworkShadow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.body).offset(SCSpacingMD);
        make.centerX.equalTo(self.body);
        make.width.lessThanOrEqualTo(self.body.mas_width).offset(-48);
        make.width.lessThanOrEqualTo(self.scrollView.mas_height).multipliedBy(0.46);
        make.width.mas_equalTo(420).priorityHigh();
        make.height.equalTo(self.artworkShadow.mas_width);
    }];
    [self.artwork mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.artworkShadow);
    }];
    [self.favoriteButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.body).offset(-SCSpacingLG);
        make.centerY.equalTo(self.titleLabel.mas_bottom);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [self.titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.body).offset(SCSpacingXL);
        make.trailing.equalTo(self.favoriteButton.mas_leading).offset(-SCSpacingXS);
        make.top.equalTo(self.artworkShadow.mas_bottom).offset(SCSpacingXL);
    }];
    [self.artistLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.equalTo(self.titleLabel);
        make.top.equalTo(self.titleLabel.mas_bottom).offset(4);
    }];
    [self.lyricPreviewButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.body).offset(SCSpacingXL);
        make.trailing.equalTo(self.body).offset(-SCSpacingXL);
        make.top.equalTo(self.artistLabel.mas_bottom).offset(SCSpacingSM);
        make.height.mas_equalTo(36);
    }];
    [self.lyricChevron mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.lyricPreviewButton).offset(-SCSpacingSM);
        make.centerY.equalTo(self.lyricPreviewButton);
        make.size.mas_equalTo(CGSizeMake(10, 14));
    }];
    [self.lyricPreviewLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.lyricPreviewButton).offset(SCSpacingSM);
        make.trailing.equalTo(self.lyricChevron.mas_leading).offset(-SCSpacingXS);
        make.centerY.equalTo(self.lyricPreviewButton);
    }];
    [self.progressView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.body).offset(SCSpacingXL);
        make.trailing.equalTo(self.body).offset(-SCSpacingXL);
        make.top.equalTo(self.lyricPreviewButton.mas_bottom).offset(SCSpacingSM);
    }];
    [self.controlsView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.equalTo(self.progressView);
        make.top.equalTo(self.progressView.mas_bottom).offset(SCSpacingSM);
        make.height.mas_equalTo(76);
    }];
    [self.deviceButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.controlsView);
        make.top.greaterThanOrEqualTo(self.controlsView.mas_bottom).offset(SCSpacingMD);
        make.top.equalTo(self.controlsView.mas_bottom).offset(SCSpacingLG).priority(100);
        make.size.mas_equalTo(CGSizeMake(44, 44));
        make.bottom.equalTo(self.body).offset(-SCSpacingSM);
    }];
    [self.queueButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.controlsView);
        make.centerY.equalTo(self.deviceButton);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [self.shareButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.queueButton.mas_leading).offset(-SCSpacingXS);
        make.centerY.equalTo(self.queueButton);
        make.size.equalTo(self.queueButton);
    }];
}

#pragma mark - Actions

- (void)lyricPressDown {
    self.lyricPreviewButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    [SCAnimation animatePressOnView:self.lyricPreviewButton pressed:YES];
}

- (void)lyricPressUp {
    self.lyricPreviewButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
    [SCAnimation animatePressOnView:self.lyricPreviewButton pressed:NO];
}

#pragma mark - Private Methods

- (void)updateArtworkPlayingScale:(BOOL)playing animated:(BOOL)animated {
    CGAffineTransform target = playing ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.94, 0.94);
    if (!animated || [SCAnimation reduceMotionEnabled]) {
        self.artworkShadow.transform = target;
        return;
    }
    if (playing == self.lastPlaying) {
        return;
    }
    [UIView animateWithDuration:0.38
                          delay:0
         usingSpringWithDamping:0.78
          initialSpringVelocity:0.3
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
                         self.artworkShadow.transform = target;
                     }
                     completion:nil];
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
