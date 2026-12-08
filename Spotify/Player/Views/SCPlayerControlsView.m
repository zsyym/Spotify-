#import "SCPlayerControlsView.h"
#import "SCPlaybackQueueManager.h"
#import "SCPlayerStyle.h"

@interface SCPlayerControlsView ()

@property (nonatomic, strong) UIView *playShadow;
@property (nonatomic, strong) UIView *modeDot;

@end

@implementation SCPlayerControlsView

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
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.playShadow.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:self.playShadow.bounds].CGPath;
    [CATransaction commit];
}

#pragma mark - Public Methods

- (void)render:(SCPlaybackSnapshot *)state {
    [SCIcon setSymbol:(state.wantsPlayback ? @"pause.fill" : @"play.fill")
                  onButton:self.playButton
        accessibilityLabel:(state.wantsPlayback ? @"Pause" : @"Play")animated:YES];

    NSString *modeSymbol = @"repeat";
    NSString *modeLabel = @"顺序播放";
    BOOL modeHighlighted = NO;
    if (state.queueSnapshot.repeatMode == SCRepeatModeOne) {
        modeSymbol = @"repeat.1";
        modeLabel = @"单曲循环";
        modeHighlighted = YES;
    } else if (state.queueSnapshot.shuffleEnabled) {
        modeSymbol = @"shuffle";
        modeLabel = @"随机播放";
        modeHighlighted = YES;
    }
    if (state.queueSnapshot.repeatMode == SCRepeatModeAll) {
        modeLabel = state.queueSnapshot.shuffleEnabled ? @"随机播放 · 列表循环" : @"列表循环";
        modeHighlighted = YES;
    }
    [SCIcon setSymbol:modeSymbol onButton:self.modeButton accessibilityLabel:modeLabel animated:YES];
    self.modeButton.tintColor = modeHighlighted ? SCColor.primaryGreen : SCColor.textSecondary;
    self.modeButton.accessibilityValue = modeLabel;
    self.modeDot.hidden = !modeHighlighted;

    BOOL canPrevious = state.track && (state.queueSnapshot.canGoBack || state.progress > 3);
    BOOL canNext = state.track &&
                   (state.queueSnapshot.upcomingItems.count > 0 ||
                    (state.queueSnapshot.repeatMode == SCRepeatModeAll && state.queueSnapshot.orderedItems.count > 0));
    self.previousButton.enabled = canPrevious;
    self.nextButton.enabled = canNext;
    self.previousButton.alpha = canPrevious ? 1.0 : 0.35;
    self.nextButton.alpha = canNext ? 1.0 : 0.35;
}

#pragma mark - UI Setup

- (void)setupUI {
    _modeButton = [SCIcon iconButtonWithSymbol:@"repeat"
                                     pointSize:19
                                        weight:UIImageSymbolWeightMedium
                                     tintColor:SCColor.textSecondary
                            accessibilityLabel:@"顺序播放"];
    _previousButton = [SCIcon iconButtonWithSymbol:@"backward.end.fill"
                                         pointSize:26
                                            weight:UIImageSymbolWeightSemibold
                                         tintColor:SCColor.textPrimary
                                accessibilityLabel:@"Previous track"];
    _nextButton = [SCIcon iconButtonWithSymbol:@"forward.end.fill"
                                     pointSize:26
                                        weight:UIImageSymbolWeightSemibold
                                     tintColor:SCColor.textPrimary
                            accessibilityLabel:@"Next track"];
    _lyricsButton = [SCIcon iconButtonWithSymbol:@"quote.bubble"
                                       pointSize:19
                                          weight:UIImageSymbolWeightMedium
                                       tintColor:SCColor.textSecondary
                              accessibilityLabel:@"Lyrics"];

    self.playShadow = [UIView new];
    self.playShadow.layer.shadowColor = UIColor.blackColor.CGColor;
    self.playShadow.layer.shadowOpacity = 0.38;
    self.playShadow.layer.shadowRadius = 16;
    self.playShadow.layer.shadowOffset = CGSizeMake(0, 6);

    _playButton = [SCIcon iconButtonWithSymbol:@"play.fill"
                                     pointSize:27
                                        weight:UIImageSymbolWeightBold
                                     tintColor:SCColor.deepBackground
                            accessibilityLabel:@"Play"];
    self.playButton.backgroundColor = UIColor.whiteColor;
    self.playButton.layer.cornerRadius = 34;
    [self.playShadow addSubview:self.playButton];

    self.modeDot = [self activeIndicatorDot];

    for (UIButton *button in
         @[ self.modeButton, self.previousButton, self.playButton, self.nextButton, self.lyricsButton ]) {
        [button addTarget:self action:@selector(pressDown:) forControlEvents:UIControlEventTouchDown];
        [button addTarget:self
                      action:@selector(pressUp:)
            forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    }

    [self addSubview:self.modeButton];
    [self addSubview:self.modeDot];
    [self addSubview:self.previousButton];
    [self addSubview:self.playShadow];
    [self addSubview:self.nextButton];
    [self addSubview:self.lyricsButton];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.playShadow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self);
        make.size.mas_equalTo(CGSizeMake(68, 68));
    }];
    [self.playButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.playShadow);
    }];
    [self.previousButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.playShadow.mas_leading).offset(-20);
        make.centerY.equalTo(self);
        make.size.mas_equalTo(CGSizeMake(48, 48));
    }];
    [self.nextButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.playShadow.mas_trailing).offset(20);
        make.centerY.equalTo(self);
        make.size.mas_equalTo(CGSizeMake(48, 48));
    }];
    [self.modeButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self);
        make.centerY.equalTo(self);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [self.lyricsButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self);
        make.centerY.equalTo(self);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [self.modeDot mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.modeButton);
        make.top.equalTo(self.modeButton.mas_bottom).offset(-6);
        make.size.mas_equalTo(CGSizeMake(4, 4));
    }];
}

#pragma mark - Actions

- (void)pressDown:(UIButton *)sender {
    [SCAnimation animatePressOnView:(sender == self.playButton ? self.playShadow : sender) pressed:YES];
}

- (void)pressUp:(UIButton *)sender {
    [SCAnimation animatePressOnView:(sender == self.playButton ? self.playShadow : sender) pressed:NO];
}

#pragma mark - Private Methods

- (UIView *)activeIndicatorDot {
    UIView *dot = [UIView new];
    dot.backgroundColor = SCColor.primaryGreen;
    dot.layer.cornerRadius = 2;
    dot.hidden = YES;
    return dot;
}

@end
