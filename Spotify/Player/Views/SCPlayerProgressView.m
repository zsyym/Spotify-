#import "SCPlayerProgressView.h"
#import "SCPlayerStyle.h"

@interface SCPlayerProgressView ()

@property (nonatomic, strong) UILabel *elapsed;
@property (nonatomic, strong) SCPlaybackSnapshot *state;
@property (nonatomic, strong) UILabel *remaining;

@end

@implementation SCPlayerProgressView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

#pragma mark - Public Methods

- (void)render:(SCPlaybackSnapshot *)state {
    if (self.state && state.sessionID != self.state.sessionID)
        [self.slider cancelScrubbing];
    self.state = state;
    self.slider.maximumValue = (float)(isfinite(state.duration) && state.duration > 0 ? state.duration : 1);
    self.slider.bufferedFraction = state.duration > 0 ? state.bufferedTime / state.duration : 0;
    self.slider.enabled =
        isfinite(state.duration) && state.duration > 0 && state.hasResource && state.state != SCPlaybackFailed;
    NSTimeInterval displayTime = self.slider.isTracking ? self.slider.value : state.progress;
    if (!self.slider.isTracking) {
        self.slider.value = state.duration > 0 ? (float)state.progress : 0;
    }
    NSTimeInterval left = MAX(0.0, state.duration - displayTime);
    self.elapsed.text = [self timeLabel:displayTime];
    self.remaining.text = state.duration > 0 ? [@"-" stringByAppendingString:[self timeLabel:left]] : @"--:--";
    self.slider.accessibilityValue = self.elapsed.text;
}

- (void)renderAudioQuality:(SCPlaybackSnapshot *)resource {
    if (!resource.hasResource) {
        self.qualityButton.hidden = YES;
        return;
    }
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSString *qualityName = resource.actualQuality == SCAudioQualityHigher
                                ? @"HIGHER"
                                : (resource.actualQuality == SCAudioQualityStandard ? @"STANDARD" : nil);
    if (qualityName.length) {
        [parts addObject:qualityName];
    }
    if (resource.bitrate.integerValue > 0) {
        NSInteger kbps = resource.bitrate.integerValue >= 1000 ? (resource.bitrate.integerValue / 1000)
                                                               : resource.bitrate.integerValue;
        [parts addObject:[NSString stringWithFormat:@"%ld KBPS", (long)kbps]];
    }
    if (resource.access == SCResourceAccessTrial) {
        [parts addObject:@"TRIAL"];
    }
    NSString *badgeText = [parts componentsJoinedByString:@" · "];
    self.qualityButton.hidden = badgeText.length == 0;
    if (badgeText.length) {
        UIButtonConfiguration *config = self.qualityButton.configuration;
        config.title = badgeText;
        self.qualityButton.configuration = config;
        self.qualityButton.accessibilityLabel = [NSString stringWithFormat:@"Audio quality %@", badgeText];
    }
}

#pragma mark - UI Setup

- (void)setupUI {
    _slider = [SCScrubberView new];
    self.slider.accessibilityLabel = @"Playback position";
    __weak typeof(self) weakSelf = self;
    self.slider.previewChanged = ^(float value) {
        weakSelf.elapsed.text = [weakSelf timeLabel:value];
        weakSelf.remaining.text =
            [@"-" stringByAppendingString:[weakSelf timeLabel:MAX(0, weakSelf.state.duration - value)]];
    };
    self.slider.scrubbingStateChanged = ^(BOOL scrubbing) {
        UIColor *target = scrubbing ? SCColor.textPrimary : SCColor.textTertiary;
        weakSelf.elapsed.textColor = target;
        weakSelf.remaining.textColor = target;
        if (!scrubbing && weakSelf.state)
            [weakSelf render:weakSelf.state];
    };

    self.elapsed = [SCTypography labelWithFont:SCTypography.tabularTime color:SCColor.textTertiary lines:1];
    self.remaining = [SCTypography labelWithFont:SCTypography.tabularTime color:SCColor.textTertiary lines:1];
    self.remaining.textAlignment = NSTextAlignmentRight;

    _qualityButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.baseForegroundColor = [UIColor colorWithWhite:1.0 alpha:0.76];
    config.background.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    config.background.strokeColor = SCColor.hairline;
    config.background.strokeWidth = 0.5;
    config.contentInsets = NSDirectionalEdgeInsetsMake(3, 10, 3, 10);
    config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *attrs = incoming.mutableCopy;
        attrs[NSFontAttributeName] = [UIFont systemFontOfSize:10 weight:UIFontWeightSemibold];
        attrs[NSKernAttributeName] = @0.6;
        return attrs;
    };
    _qualityButton.configuration = config;
    _qualityButton.hidden = YES;

    [self addSubview:self.slider];
    [self addSubview:self.elapsed];
    [self addSubview:self.remaining];
    [self addSubview:self.qualityButton];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.slider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.top.equalTo(self);
        make.height.mas_equalTo(32);
    }];
    [self.elapsed mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self);
        make.top.equalTo(self.slider.mas_bottom).offset(2);
        make.bottom.equalTo(self);
    }];
    [self.remaining mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self);
        make.centerY.equalTo(self.elapsed);
    }];
    [self.qualityButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self);
        make.centerY.equalTo(self.elapsed);
        make.leading.greaterThanOrEqualTo(self.elapsed.mas_trailing).offset(SCSpacingXS);
        make.trailing.lessThanOrEqualTo(self.remaining.mas_leading).offset(-SCSpacingXS);
    }];
}

#pragma mark - Private Methods

- (NSString *)timeLabel:(NSTimeInterval)seconds {
    NSInteger whole = MAX(0, (NSInteger)llround(floor(seconds)));
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(whole / 60), (long)(whole % 60)];
}

@end
