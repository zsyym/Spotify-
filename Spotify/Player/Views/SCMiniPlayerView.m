#import "SCMiniPlayerView.h"
#import "SCPlaybackQueueManager.h"
#import "SCArtworkImageView.h"
#import "SCPlayerStyle.h"

@interface SCMiniPlayerView ()

@property (nonatomic, strong) UIVisualEffectView *blurBackground;
@property (nonatomic, strong) UIView *ambientTintView;
@property (nonatomic, strong) SCArtworkImageView *artwork;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UIView *progressTrack;
@property (nonatomic, strong) CALayer *progressFillLayer;
@property (nonatomic, assign) CGFloat progressRatio;
@property (nonatomic, copy) NSString *currentTrackID;
@property (nonatomic, copy) NSString *artworkKey;
@property (nonatomic, assign) NSUInteger ambientToken;

@end

@implementation SCMiniPlayerView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self layoutProgressFill];
}

#pragma mark - Public Methods

- (void)render:(SCPlaybackSnapshot *)state {
    SCPlaybackTrack *track = state.track;
    BOOL trackChanged = ![self.currentTrackID isEqualToString:track.identifier];
    self.currentTrackID = track.identifier;

    NSString *cacheKey = track.artworkURL.absoluteString ?: (track.artworkName ?: track.identifier);
    if (trackChanged || ![self.artworkKey isEqual:cacheKey]) {
        [self updateAmbientTintFromImage:nil cacheKey:nil];
        self.artworkKey = cacheKey;
        __weak typeof(self) weakSelf = self;
        [self.artwork showURL:track.artworkURL
              placeholderName:track.artworkName
                   completion:^(UIImage *image) {
                       [weakSelf updateAmbientTintFromImage:image cacheKey:cacheKey];
                   }];
    }

    self.titleLabel.text = track.title;
    self.artistLabel.text = state.statusMessage ?: track.artistName ?: track.subtitle;
    self.openButton.accessibilityLabel =
        [NSString stringWithFormat:@"Open player, %@, %@", self.titleLabel.text ?: @"", self.artistLabel.text ?: @""];
    [SCIcon setSymbol:(state.wantsPlayback ? @"pause.fill" : @"play.fill")
                  onButton:self.playButton
        accessibilityLabel:(state.wantsPlayback ? @"Pause" : @"Play")animated:YES];

    BOOL canSkipNext = state.track && (state.queueSnapshot.upcomingItems.count > 0 ||
                                       state.queueSnapshot.repeatMode == SCRepeatModeAll);
    self.nextButton.enabled = canSkipNext;
    self.nextButton.alpha = canSkipNext ? 1.0 : 0.35;

    [self updateProgress:state];
}

- (void)updateProgress:(SCPlaybackSnapshot *)state {
    CGFloat ratio = state.duration > 0 ? (CGFloat)(state.progress / state.duration) : 0.0;
    self.progressRatio = MAX(0.0, MIN(1.0, ratio));
    [self layoutProgressFill];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.clipsToBounds = YES;

    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark];
    self.blurBackground = [[UIVisualEffectView alloc] initWithEffect:blur];
    self.blurBackground.userInteractionEnabled = NO;

    self.ambientTintView = [UIView new];
    self.ambientTintView.userInteractionEnabled = NO;

    if (@available(iOS 26.0, *)) {
        // Blend natively inside the iOS 26 Liquid Glass UITabAccessory capsule.
        self.backgroundColor = UIColor.clearColor;
        self.blurBackground.hidden = YES;
        self.ambientTintView.backgroundColor = [[SCGradient defaultAmbientColor] colorWithAlphaComponent:0.16];
    } else {
        self.backgroundColor = [SCColor.surface colorWithAlphaComponent:0.75];
        self.layer.cornerRadius = SCCornerRadiusLG;
        self.layer.borderWidth = 0.75;
        self.layer.borderColor = SCColor.glassBorder.CGColor;
        self.ambientTintView.backgroundColor = [[SCGradient defaultAmbientColor] colorWithAlphaComponent:0.26];
    }

    self.artwork = [SCArtworkImageView new];
    self.artwork.clipsToBounds = YES;
    self.artwork.layer.cornerRadius = SCCornerRadiusSM;
    self.artwork.layer.borderWidth = 0.5;
    self.artwork.layer.borderColor = SCColor.glassBorder.CGColor;
    self.artwork.contentMode = UIViewContentModeScaleAspectFill;

    self.titleLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:14 weight:UIFontWeightSemibold]
                                            color:SCColor.textPrimary
                                            lines:1];
    self.artistLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:12 weight:UIFontWeightRegular]
                                             color:SCColor.textSecondary
                                             lines:1];

    _openButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _playButton = [SCIcon iconButtonWithSymbol:@"play.fill"
                                     pointSize:18
                                        weight:UIImageSymbolWeightBold
                                     tintColor:SCColor.textPrimary
                            accessibilityLabel:@"Play"];
    _nextButton = [SCIcon iconButtonWithSymbol:@"forward.fill"
                                     pointSize:16
                                        weight:UIImageSymbolWeightSemibold
                                     tintColor:SCColor.textPrimary
                            accessibilityLabel:@"Next track"];

    self.progressTrack = [UIView new];
    self.progressTrack.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
    self.progressTrack.layer.cornerRadius = 1.0;
    self.progressTrack.clipsToBounds = YES;
    self.progressTrack.userInteractionEnabled = NO;

    self.progressFillLayer = [CALayer layer];
    self.progressFillLayer.backgroundColor = SCColor.primaryGreen.CGColor;
    self.progressFillLayer.cornerRadius = 1.0;
    [self.progressTrack.layer addSublayer:self.progressFillLayer];

    for (UIView *view in @[
             self.blurBackground,
             self.ambientTintView,
             self.artwork,
             self.titleLabel,
             self.artistLabel,
             self.openButton,
             self.playButton,
             self.nextButton,
             self.progressTrack
         ]) {
        [self addSubview:view];
    }
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.blurBackground mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self);
    }];
    [self.ambientTintView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self);
    }];
    [self.artwork mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self).offset(SCSpacingSM);
        make.centerY.equalTo(self).offset(-1);
        make.height.lessThanOrEqualTo(self.mas_height).offset(-12);
        make.height.mas_equalTo(40).priorityHigh();
        make.width.equalTo(self.artwork.mas_height);
    }];
    [self.nextButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self).offset(-SCSpacingXS);
        make.top.bottom.equalTo(self);
        make.width.mas_equalTo(40);
    }];
    [self.playButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.nextButton.mas_leading);
        make.top.bottom.equalTo(self);
        make.width.mas_equalTo(42);
    }];
    [self.titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.artwork.mas_trailing).offset(SCSpacingSM);
        make.trailing.equalTo(self.playButton.mas_leading).offset(-SCSpacingXXS);
        make.bottom.equalTo(self.mas_centerY);
    }];
    [self.artistLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.equalTo(self.titleLabel);
        make.top.equalTo(self.titleLabel.mas_bottom).offset(1);
    }];
    [self.openButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.top.bottom.equalTo(self);
        make.trailing.equalTo(self.playButton.mas_leading);
    }];
    [self.progressTrack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self).offset(14);
        make.trailing.equalTo(self).offset(-14);
        make.bottom.equalTo(self).offset(-2);
        make.height.mas_equalTo(2);
    }];
}

#pragma mark - Private Methods

- (void)layoutProgressFill {
    CGFloat width = CGRectGetWidth(self.progressTrack.bounds) * self.progressRatio;
    CGFloat height = CGRectGetHeight(self.progressTrack.bounds);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.progressFillLayer.frame = (CGRect){CGPointZero, CGSizeMake(MAX(0.0, width), height)};
    [CATransaction commit];
}

- (void)updateAmbientTintFromImage:(UIImage *)image cacheKey:(NSString *)cacheKey {
    NSUInteger token = ++self.ambientToken;
    __weak typeof(self) weakSelf = self;
    [SCGradient extractAmbientColorFromImage:image
                                    cacheKey:cacheKey
                                  completion:^(UIColor *color) {
                                      __strong typeof(weakSelf) self = weakSelf;
                                      if (!self || self.ambientToken != token) {
                                          return;
                                      }
                                      CGFloat alpha = 0.26;
                                      if (@available(iOS 26.0, *)) {
                                          alpha = 0.16;
                                      }
                                      UIColor *target = [color colorWithAlphaComponent:alpha];
                                      if ([SCAnimation reduceMotionEnabled]) {
                                          self.ambientTintView.backgroundColor = target;
                                      } else {
                                          [UIView animateWithDuration:SCAnimationDurationStandard
                                                           animations:^{
                                                               self.ambientTintView.backgroundColor = target;
                                                           }];
                                      }
                                  }];
}

@end
