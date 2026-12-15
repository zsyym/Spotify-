#import "SCPlayerView.h"
#import <AVKit/AVKit.h>
#import "SCArtworkImageView.h"
#import "SCKaraokeLyricLabel.h"
#import "SCPlayerStyle.h"

@interface SCPlayerInlineLyricRow : UIControl

@property (nonatomic, strong, readonly) SCKaraokeLyricLabel *label;
@property (nonatomic, assign) NSTimeInterval startTime;
@property (nonatomic, assign) BOOL currentLine;
@property (nonatomic, assign) BOOL seekable;

@end

@implementation SCPlayerInlineLyricRow

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) {
        return nil;
    }
    [self setupUI];
    [self setupConstraints];
    return self;
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = UIColor.clearColor;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;

    _label = [SCKaraokeLyricLabel new];
    _label.numberOfLines = 1;
    _label.lineBreakMode = NSLineBreakByTruncatingTail;
    _label.userInteractionEnabled = NO;
    _label.layer.shadowColor = UIColor.whiteColor.CGColor;
    _label.layer.shadowRadius = 6.0;
    _label.layer.shadowOffset = CGSizeZero;
    _label.layer.shadowOpacity = 0.0;
    [self addSubview:_label];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.label mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self).offset(2);
        make.bottom.equalTo(self).offset(-2);
        make.leading.trailing.equalTo(self);
    }];
}

#pragma mark - Public Methods

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.65 : 1.0;
}

@end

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
@property (nonatomic, strong) AVRoutePickerView *routePicker;
@property (nonatomic, strong) UIView *lyricPreviewContainer;
@property (nonatomic, strong) UIStackView *lyricPreviewStack;
@property (nonatomic, strong) MASConstraint *lyricContainerHeightConstraint;
@property (nonatomic, copy) NSArray<SCPlayerInlineLyricRow *> *lyricRows;
@property (nonatomic, weak, nullable) SCPlayerInlineLyricRow *activeLyricRow;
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

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (![previousTraitCollection.preferredContentSizeCategory
            isEqualToString:self.traitCollection.preferredContentSizeCategory]) {
        [self.lyricContainerHeightConstraint setOffset:[self reservedLyricPreviewHeight]];
    }
}

#pragma mark - Public Methods

- (UIView *)transitionArtworkView {
    return self.artwork;
}

- (void)render:(SCPlaybackSnapshot *)state {
    [self render:state changes:SCPlaybackChangeAll];
}

- (BOOL)canBeginDismissAtPoint:(CGPoint)point {
    CGPoint local = [self convertPoint:point toView:self.progressView];
    if (CGRectContainsPoint(self.progressView.bounds, local) || self.progressView.slider.isTracking)
        return NO;
    return self.scrollView.contentOffset.y <= -self.scrollView.adjustedContentInset.top + 1;
}

- (void)render:(SCPlaybackSnapshot *)state changes:(SCPlaybackChanges)changes {
    if (!(changes & ~(SCPlaybackChangeProgress | SCPlaybackChangeBuffer))) {
        [self.progressView render:state];
        return;
    }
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
                                   self.artistLabel.text = track.displaySubtitle;
                               }];
    } else {
        self.titleLabel.text = track.title;
        self.artistLabel.text = track.displaySubtitle;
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

- (void)renderLyricLines:(NSArray<SCLyricLine *> *)lines
             activeIndex:(NSInteger)activeIndex
                   timed:(BOOL)timed
                progress:(CGFloat)progress
              statusText:(nullable NSString *)statusText {
    UIFont *activeFont = [SCTypography scaledFontOfSize:16 weight:UIFontWeightBold];
    UIFont *inactiveFont = [SCTypography scaledFontOfSize:14 weight:UIFontWeightMedium];
    UIColor *grayColor = [UIColor colorWithWhite:1.0 alpha:0.38];
    self.activeLyricRow = nil;

    if (lines.count == 0) {
        NSString *fallback = statusText.length ? statusText : @"暂无歌词";
        for (NSUInteger i = 0; i < self.lyricRows.count; i++) {
            SCPlayerInlineLyricRow *row = self.lyricRows[i];
            row.hidden = (i > 0);
            row.currentLine = NO;
            row.seekable = NO;
            row.startTime = 0;
            row.label.numberOfLines = 1;
            row.label.layer.shadowOpacity = 0.0;
            if (i == 0) {
                [row.label setLyricText:fallback
                                   font:inactiveFont
                          inactiveColor:grayColor
                            activeColor:UIColor.whiteColor
                               progress:0.0];
                row.accessibilityLabel = fallback;
            }
        }
        return;
    }

    NSInteger count = (NSInteger)lines.count;
    NSInteger startIndex = 0;
    if (timed && activeIndex != NSNotFound) {
        if (activeIndex <= 0) {
            startIndex = 0;
        } else if (activeIndex >= count - 1 && count >= 3) {
            startIndex = count - 3;
        } else {
            startIndex = activeIndex - 1;
        }
    }

    for (NSInteger slot = 0; slot < (NSInteger)self.lyricRows.count; slot++) {
        SCPlayerInlineLyricRow *row = self.lyricRows[slot];
        NSInteger lineIndex = startIndex + slot;
        if (lineIndex >= count) {
            row.hidden = YES;
            row.currentLine = NO;
            row.seekable = NO;
            continue;
        }
        SCLyricLine *line = lines[lineIndex];
        BOOL isCurrent = timed && activeIndex != NSNotFound && lineIndex == activeIndex;
        row.hidden = NO;
        row.startTime = line.startTime;
        row.currentLine = isCurrent;
        row.seekable = timed;
        row.label.numberOfLines = isCurrent ? 2 : 1;
        row.label.layer.shadowOpacity = isCurrent ? 0.22 : 0.0;
        [row.label setTimedLine:line];
        [row.label setLyricText:line.text
                           font:(isCurrent ? activeFont : inactiveFont)inactiveColor:grayColor
                    activeColor:UIColor.whiteColor
                       progress:(isCurrent ? progress : 0.0)];
        row.accessibilityLabel = line.text;
        row.accessibilityHint = (timed && !isCurrent) ? @"跳转到该句歌词" : @"打开完整歌词";
        if (isCurrent) {
            self.activeLyricRow = row;
        }
    }
}

- (void)updateInlineLyricTimeMs:(int64_t)time {
    [self.activeLyricRow.label updateTimeMs:time];
}

- (void)updateInlineLyricProgress:(CGFloat)progress {
    [self.activeLyricRow.label updateKaraokeProgress:progress];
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

    NSMutableArray<SCPlayerInlineLyricRow *> *rows = [NSMutableArray arrayWithCapacity:3];
    for (NSInteger i = 0; i < 3; i++) {
        SCPlayerInlineLyricRow *row = [SCPlayerInlineLyricRow new];
        [row addTarget:self action:@selector(handleInlineLyricTap:) forControlEvents:UIControlEventTouchUpInside];
        [rows addObject:row];
    }
    self.lyricRows = rows;
    self.lyricPreviewContainer = [UIView new];
    self.lyricPreviewContainer.backgroundColor = UIColor.clearColor;
    self.lyricPreviewContainer.clipsToBounds = YES;

    self.lyricPreviewStack = [[UIStackView alloc] initWithArrangedSubviews:rows];
    self.lyricPreviewStack.axis = UILayoutConstraintAxisVertical;
    self.lyricPreviewStack.spacing = 4;
    self.lyricPreviewStack.backgroundColor = UIColor.clearColor;
    [self.lyricPreviewContainer addSubview:self.lyricPreviewStack];
    [self renderLyricLines:@[] activeIndex:NSNotFound timed:NO progress:0.0 statusText:@"正在加载歌词…"];

    _progressView = [SCPlayerProgressView new];
    _controlsView = [SCPlayerControlsView new];
    _deviceButton = [SCIcon iconButtonWithSymbol:@"airplayaudio"
                                       pointSize:19
                                          weight:UIImageSymbolWeightMedium
                                       tintColor:SCColor.textSecondary
                              accessibilityLabel:@"Audio output"];
    [self.deviceButton setImage:nil forState:UIControlStateNormal];
    self.deviceButton.isAccessibilityElement = NO;
    self.routePicker = [AVRoutePickerView new];
    self.routePicker.tintColor = UIColor.whiteColor;
    self.routePicker.activeTintColor = SCColor.primaryGreen;
    [self.deviceButton addSubview:self.routePicker];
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
             self.lyricPreviewContainer,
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
        make.top.equalTo(self.body).offset(SCSpacingSM);
        make.centerX.equalTo(self.body);
        make.width.lessThanOrEqualTo(self.body.mas_width).offset(-48);
        make.width.lessThanOrEqualTo(self.scrollView.mas_height).multipliedBy(0.41);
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
        make.top.equalTo(self.artworkShadow.mas_bottom).offset(SCSpacingLG);
    }];
    [self.artistLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.equalTo(self.titleLabel);
        make.top.equalTo(self.titleLabel.mas_bottom).offset(4);
    }];
    [self.lyricPreviewContainer mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.body).offset(SCSpacingXL);
        make.trailing.equalTo(self.body).offset(-SCSpacingXL);
        make.top.equalTo(self.artistLabel.mas_bottom).offset(SCSpacingSM);
        self.lyricContainerHeightConstraint = make.height.mas_equalTo([self reservedLyricPreviewHeight]);
    }];
    [self.lyricPreviewStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.equalTo(self.lyricPreviewContainer);
        make.centerY.equalTo(self.lyricPreviewContainer);
        make.top.greaterThanOrEqualTo(self.lyricPreviewContainer);
        make.bottom.lessThanOrEqualTo(self.lyricPreviewContainer);
    }];
    [self.progressView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.body).offset(SCSpacingXL);
        make.trailing.equalTo(self.body).offset(-SCSpacingXL);
        make.top.equalTo(self.lyricPreviewContainer.mas_bottom).offset(SCSpacingSM);
    }];
    [self.controlsView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.equalTo(self.progressView);
        make.top.equalTo(self.progressView.mas_bottom).offset(SCSpacingSM);
        make.height.mas_equalTo(76);
    }];
    [self.routePicker mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.deviceButton);
    }];
    [self.deviceButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.controlsView);
        make.top.greaterThanOrEqualTo(self.controlsView.mas_bottom).offset(SCSpacingSM);
        make.top.equalTo(self.controlsView.mas_bottom).offset(SCSpacingMD).priority(100);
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

- (void)handleInlineLyricTap:(SCPlayerInlineLyricRow *)row {
    [SCAnimation impactLight];
    if (row.seekable && !row.currentLine) {
        if (self.seekLyricAction) {
            self.seekLyricAction(row.startTime);
        }
        return;
    }
    if (self.openLyricsAction) {
        self.openLyricsAction();
    }
}

#pragma mark - Private Methods

- (CGFloat)reservedLyricPreviewHeight {
    UIFont *activeFont = [SCTypography scaledFontOfSize:16 weight:UIFontWeightBold];
    UIFont *inactiveFont = [SCTypography scaledFontOfSize:14 weight:UIFontWeightMedium];
    // Reserve stable space for 1 single inactive line + 1 up-to-two-line active line + 1 single inactive line.
    return ceil(activeFont.lineHeight * 2.0 + inactiveFont.lineHeight * 2.0 + 20.0);
}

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
