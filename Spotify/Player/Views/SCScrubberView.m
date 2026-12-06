#import "SCScrubberView.h"
#import "SCMusicStyle.h"

@interface SCScrubberView ()

@property (nonatomic, strong) UIView *trackContainer;
@property (nonatomic, strong) CALayer *fillLayer;
@property (nonatomic, strong) CALayer *bufferLayer;
@property (nonatomic, strong) UIView *thumbView;
@property (nonatomic, assign) BOOL scrubbing;

@end

@implementation SCScrubberView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _maximumValue = 1.0f;
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self updateTrackGeometryAnimated:NO];
}

#pragma mark - Public Methods

- (void)setValue:(float)value {
    float clamped = MAX(0.0f, MIN(self.maximumValue, value));
    if (fabsf(clamped - _value) < 0.0001f) {
        return;
    }
    _value = clamped;
    [self updateTrackGeometryAnimated:NO];
}

- (void)setMaximumValue:(float)maximumValue {
    _maximumValue = MAX(0.0f, maximumValue);
    _value = MIN(_value, _maximumValue);
    [self updateTrackGeometryAnimated:NO];
}

- (void)setBufferedFraction:(CGFloat)value {
    _bufferedFraction = isfinite(value) ? MAX(0, MIN(1, value)) : 0;
    [self updateTrackGeometryAnimated:NO];
}

- (void)cancelScrubbing {
    [self finishScrubbing];
}

- (BOOL)isTracking {
    return self.scrubbing;
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = UIColor.clearColor;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitAdjustable;

    self.trackContainer = [UIView new];
    self.trackContainer.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.20];
    self.trackContainer.layer.cornerRadius = 2.0;
    self.trackContainer.clipsToBounds = YES;
    self.trackContainer.userInteractionEnabled = NO;

    self.bufferLayer = [CALayer layer];
    self.bufferLayer.backgroundColor = [UIColor colorWithWhite:1 alpha:0.3].CGColor;
    [self.trackContainer.layer addSublayer:self.bufferLayer];
    self.fillLayer = [CALayer layer];
    self.fillLayer.backgroundColor = UIColor.whiteColor.CGColor;
    self.fillLayer.cornerRadius = 2.0;
    [self.trackContainer.layer addSublayer:self.fillLayer];

    self.thumbView = [UIView new];
    self.thumbView.backgroundColor = UIColor.whiteColor;
    self.thumbView.layer.cornerRadius = 5.0;
    self.thumbView.layer.shadowColor = UIColor.blackColor.CGColor;
    self.thumbView.layer.shadowOpacity = 0.35;
    self.thumbView.layer.shadowRadius = 4.0;
    self.thumbView.layer.shadowOffset = CGSizeMake(0, 1);
    self.thumbView.userInteractionEnabled = NO;

    [self addSubview:self.trackContainer];
    [self addSubview:self.thumbView];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.trackContainer mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.centerY.equalTo(self);
        make.height.mas_equalTo(4.0);
    }];
    [self.thumbView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerY.equalTo(self.trackContainer);
        make.centerX.equalTo(self.trackContainer.mas_left);
        make.size.mas_equalTo(CGSizeMake(10.0, 10.0));
    }];
}

#pragma mark - Actions

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (!self.enabled || self.maximumValue <= 0.0f) {
        return NO;
    }
    self.scrubbing = YES;
    [SCAnimation impactLight];
    [self updateScrubbingAppearance:YES];
    [self updateValueForTouch:touch];
    if (self.scrubbingStateChanged) {
        self.scrubbingStateChanged(YES);
    }
    return YES;
}

- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (!self.scrubbing)
        return NO;
    [self updateValueForTouch:touch];
    return YES;
}

- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (!self.scrubbing)
        return;
    if (touch)
        [self updateValueForTouch:touch];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
    [self finishScrubbing];
}

- (void)cancelTrackingWithEvent:(UIEvent *)event {
    [self finishScrubbing];
}

- (void)accessibilityIncrement {
    if (!self.enabled || self.maximumValue <= 0.0f) {
        return;
    }
    self.value = MIN(self.maximumValue, self.value + 5.0f);
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

- (void)accessibilityDecrement {
    if (!self.enabled || self.maximumValue <= 0.0f) {
        return;
    }
    self.value = MAX(0.0f, self.value - 5.0f);
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

#pragma mark - Private Methods

- (void)finishScrubbing {
    self.scrubbing = NO;
    [self updateScrubbingAppearance:NO];
    if (self.scrubbingStateChanged) {
        self.scrubbingStateChanged(NO);
    }
}

- (void)updateValueForTouch:(UITouch *)touch {
    CGFloat width = CGRectGetWidth(self.trackContainer.bounds);
    if (width <= 0.0) {
        return;
    }
    CGPoint point = [touch locationInView:self.trackContainer];
    CGFloat fraction = MAX(0.0, MIN(1.0, point.x / width));
    self.value = (float)(fraction * self.maximumValue);
    if (self.previewChanged)
        self.previewChanged(self.value);
}

- (void)updateScrubbingAppearance:(BOOL)active {
    CGFloat trackHeight = active ? 7.0 : 4.0;
    [self.trackContainer mas_updateConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(trackHeight);
    }];
    dispatch_block_t updates = ^{
        self.trackContainer.layer.cornerRadius = trackHeight * 0.5;
        self.fillLayer.cornerRadius = trackHeight * 0.5;
        self.thumbView.transform = active ? CGAffineTransformMakeScale(1.35, 1.35) : CGAffineTransformIdentity;
        [self layoutIfNeeded];
    };
    if ([SCAnimation reduceMotionEnabled]) {
        updates();
    } else {
        [UIView animateWithDuration:SCAnimationDurationFast
                              delay:0
             usingSpringWithDamping:0.8
              initialSpringVelocity:0.5
                            options:UIViewAnimationOptionAllowUserInteraction |
                                    UIViewAnimationOptionBeginFromCurrentState
                         animations:updates
                         completion:nil];
    }
}

- (void)updateTrackGeometryAnimated:(BOOL)animated {
    CGFloat width = CGRectGetWidth(self.trackContainer.bounds);
    CGFloat height = CGRectGetHeight(self.trackContainer.bounds);
    CGFloat fraction = self.maximumValue > 0.0f ? MAX(0.0, MIN(1.0, self.value / self.maximumValue)) : 0.0;
    CGFloat fillWidth = width * fraction;
    [CATransaction begin];
    [CATransaction setDisableActions:!animated];
    self.bufferLayer.frame = (CGRect){CGPointZero, CGSizeMake(width * self.bufferedFraction, height)};
    self.fillLayer.frame = (CGRect){CGPointZero, CGSizeMake(fillWidth, height)};
    self.fillLayer.cornerRadius = height * 0.5;
    [CATransaction commit];
    [self.thumbView mas_updateConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.trackContainer.mas_left).offset(fillWidth);
    }];
}

@end
