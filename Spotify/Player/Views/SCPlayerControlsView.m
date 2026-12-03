#import "SCPlayerControlsView.h"
#import "SCPlayerStyle.h"
#import "SCPlaybackQueueManager.h"

@interface SCPlayerControlsView ()

@property (nonatomic, strong) UIView *playShadow;
@property (nonatomic, strong) UIView *shuffleDot;
@property (nonatomic, strong) UIView *repeatDot;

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

    BOOL shuffleActive = state.queueSnapshot.shuffleEnabled;
    BOOL repeatActive = state.queueSnapshot.repeatMode != SCRepeatModeOff;
    self.shuffleButton.tintColor = shuffleActive ? SCColor.primaryGreen : SCColor.textSecondary;
    self.shuffleDot.hidden = !shuffleActive;
    self.shuffleButton.accessibilityValue = shuffleActive ? @"On" : @"Off";

    self.repeatButton.tintColor = repeatActive ? SCColor.primaryGreen : SCColor.textSecondary;
    self.repeatDot.hidden = !repeatActive;
    [SCIcon setSymbol:(state.queueSnapshot.repeatMode == SCRepeatModeOne ? @"repeat.1" : @"repeat")
                  onButton:self.repeatButton
        accessibilityLabel:@"Repeat"
                  animated:YES];
    self.repeatButton.accessibilityValue = @[ @"Off", @"Queue", @"One" ][state.queueSnapshot.repeatMode];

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
    _shuffleButton = [SCIcon iconButtonWithSymbol:@"shuffle"
                                        pointSize:19
                                           weight:UIImageSymbolWeightMedium
                                        tintColor:SCColor.textSecondary
                               accessibilityLabel:@"Shuffle"];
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
    _repeatButton = [SCIcon iconButtonWithSymbol:@"repeat"
                                       pointSize:19
                                          weight:UIImageSymbolWeightMedium
                                       tintColor:SCColor.textSecondary
                              accessibilityLabel:@"Repeat"];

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

    self.shuffleDot = [self activeIndicatorDot];
    self.repeatDot = [self activeIndicatorDot];

    for (UIButton *button in
         @[ self.shuffleButton, self.previousButton, self.playButton, self.nextButton, self.repeatButton ]) {
        [button addTarget:self action:@selector(pressDown:) forControlEvents:UIControlEventTouchDown];
        [button addTarget:self
                      action:@selector(pressUp:)
            forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    }

    [self addSubview:self.shuffleButton];
    [self addSubview:self.shuffleDot];
    [self addSubview:self.previousButton];
    [self addSubview:self.playShadow];
    [self addSubview:self.nextButton];
    [self addSubview:self.repeatButton];
    [self addSubview:self.repeatDot];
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
    [self.shuffleButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self);
        make.centerY.equalTo(self);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [self.repeatButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self);
        make.centerY.equalTo(self);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [self.shuffleDot mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.shuffleButton);
        make.top.equalTo(self.shuffleButton.mas_bottom).offset(-6);
        make.size.mas_equalTo(CGSizeMake(4, 4));
    }];
    [self.repeatDot mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.repeatButton);
        make.top.equalTo(self.repeatButton.mas_bottom).offset(-6);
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
