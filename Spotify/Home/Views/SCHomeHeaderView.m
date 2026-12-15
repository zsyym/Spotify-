#import "SCHomeHeaderView.h"
#import "SCMusicStyle.h"
#import "SCProfileAvatar.h"

@interface SCHomeHeaderView ()

@property (nonatomic, strong) UIVisualEffectView *backdropBlur;
@property (nonatomic, strong) CAGradientLayer *backdropFadeMask;
@property (nonatomic, strong) UIView *backdropTintView;
@property (nonatomic, strong) UIView *reduceTransparencyBackdrop;
@property (nonatomic, strong) UIView *reduceTransparencyDivider;
@property (nonatomic, strong) UIButton *avatarButton;
@property (nonatomic, strong) UIScrollView *filterScrollView;
@property (nonatomic, strong) UIStackView *filterStack;
@property (nonatomic, strong) NSArray<UIButton *> *filterButtons;
@property (nonatomic, copy, readwrite) NSString *selectedFilter;
@property (nonatomic, assign) CGFloat scrollProgress;

@end

@implementation SCHomeHeaderView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) {
        return nil;
    }
    [self setupUI];
    [self setupConstraints];
    [self applyAccessibilityTransparencyAppearance];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(accessibilityTransparencyChanged:)
                                               name:UIAccessibilityReduceTransparencyStatusDidChangeNotification
                                             object:nil];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.backdropFadeMask.frame = self.backdropBlur.bounds;
    [CATransaction commit];
}

#pragma mark - Public Methods

- (void)updateScrollProgress:(CGFloat)progress {
    self.scrollProgress = MAX(0.0, MIN(1.0, progress));
    [self applyBackdropOpacity];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = UIColor.clearColor;
    self.opaque = NO;
    self.selectedFilter = @"All";

    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
    self.backdropBlur = [[UIVisualEffectView alloc] initWithEffect:blur];
    self.backdropBlur.userInteractionEnabled = NO;
    self.backdropFadeMask = [CAGradientLayer layer];
    self.backdropFadeMask.colors = @[
        (id)UIColor.blackColor.CGColor,
        (id)UIColor.blackColor.CGColor,
        (id)[UIColor colorWithWhite:0.0 alpha:0.65].CGColor,
        (id)UIColor.clearColor.CGColor
    ];
    self.backdropFadeMask.locations = @[ @0.0, @0.72, @0.90, @1.0 ];
    self.backdropBlur.layer.mask = self.backdropFadeMask;
    [self addSubview:self.backdropBlur];

    self.backdropTintView = [UIView new];
    self.backdropTintView.backgroundColor = [SCColor.background colorWithAlphaComponent:0.28];
    self.backdropTintView.userInteractionEnabled = NO;
    [self.backdropBlur.contentView addSubview:self.backdropTintView];

    self.reduceTransparencyBackdrop = [UIView new];
    self.reduceTransparencyBackdrop.backgroundColor = [SCColor.background colorWithAlphaComponent:0.96];
    self.reduceTransparencyBackdrop.userInteractionEnabled = NO;
    self.reduceTransparencyBackdrop.hidden = YES;
    [self addSubview:self.reduceTransparencyBackdrop];

    self.reduceTransparencyDivider = [UIView new];
    self.reduceTransparencyDivider.backgroundColor = SCColor.hairline;
    self.reduceTransparencyDivider.userInteractionEnabled = NO;
    [self.reduceTransparencyBackdrop addSubview:self.reduceTransparencyDivider];

    self.avatarButton = [SCProfileAvatarButton new];
    self.avatarButton.accessibilityLabel = @"Open sidebar";
    self.avatarButton.layer.shadowColor = UIColor.blackColor.CGColor;
    self.avatarButton.layer.shadowOpacity = 0.28;
    self.avatarButton.layer.shadowRadius = 6.0;
    self.avatarButton.layer.shadowOffset = CGSizeMake(0, 2);
    [self.avatarButton addTarget:self action:@selector(showProfile) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.avatarButton];

    self.filterScrollView = [UIScrollView new];
    self.filterScrollView.backgroundColor = UIColor.clearColor;
    self.filterScrollView.showsHorizontalScrollIndicator = NO;
    self.filterScrollView.clipsToBounds = NO;
    [self addSubview:self.filterScrollView];

    NSMutableArray<UIButton *> *buttons = [NSMutableArray new];
    for (NSString *title in @[ @"All", @"Music", @"Podcasts" ]) {
        UIButton *button = [self filterButtonWithTitle:title];
        button.selected = [title isEqualToString:@"All"];
        [button addTarget:self action:@selector(selectFilter:) forControlEvents:UIControlEventTouchUpInside];
        [buttons addObject:button];
    }
    self.filterButtons = buttons;

    self.filterStack = [[UIStackView alloc] initWithArrangedSubviews:buttons];
    self.filterStack.alignment = UIStackViewAlignmentCenter;
    self.filterStack.spacing = SCSpacingXS;
    [self.filterScrollView addSubview:self.filterStack];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.backdropBlur mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.leading.trailing.equalTo(self);
        make.bottom.equalTo(self).offset(8);
    }];
    [self.backdropTintView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.backdropBlur.contentView);
    }];
    [self.reduceTransparencyBackdrop mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self);
    }];
    [self.reduceTransparencyDivider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.bottom.equalTo(self.reduceTransparencyBackdrop);
        make.height.mas_equalTo(0.5);
    }];
    [self.avatarButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.mas_safeAreaLayoutGuideTop).offset(SCSpacingXS);
        make.leading.equalTo(self).offset(SCPageHorizontalMargin);
        make.size.mas_equalTo(CGSizeMake(36, 36));
        make.bottom.equalTo(self).offset(-SCSpacingXS);
    }];
    [self.filterScrollView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.avatarButton.mas_trailing).offset(SCSpacingSM);
        make.trailing.equalTo(self);
        make.centerY.equalTo(self.avatarButton);
        make.height.mas_equalTo(36);
    }];
    [self.filterStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(SCGuideAttribute(self.filterScrollView.contentLayoutGuide, NSLayoutAttributeLeading));
        make.trailing.equalTo(SCGuideAttribute(self.filterScrollView.contentLayoutGuide, NSLayoutAttributeTrailing))
            .offset(-SCPageHorizontalMargin);
        make.top.equalTo(SCGuideAttribute(self.filterScrollView.contentLayoutGuide, NSLayoutAttributeTop));
        make.bottom.equalTo(SCGuideAttribute(self.filterScrollView.contentLayoutGuide, NSLayoutAttributeBottom));
        make.height.equalTo(SCGuideAttribute(self.filterScrollView.frameLayoutGuide, NSLayoutAttributeHeight));
    }];
    for (UIButton *button in self.filterButtons) {
        [button mas_makeConstraints:^(MASConstraintMaker *make) {
            make.height.mas_equalTo(34);
        }];
    }
}

#pragma mark - Actions

- (void)selectFilter:(UIButton *)sender {
    if (sender.selected) {
        return;
    }
    [SCAnimation selectionChanged];
    for (UIButton *button in self.filterButtons) {
        button.selected = button == sender;
    }
    self.selectedFilter = sender.configuration.title;
}

- (void)showProfile {
    [SCAnimation impactLight];
    if (self.profileAction) {
        self.profileAction();
    }
}

- (void)accessibilityTransparencyChanged:(NSNotification *)notification {
    [self applyAccessibilityTransparencyAppearance];
}

#pragma mark - Private Methods

- (void)applyAccessibilityTransparencyAppearance {
    BOOL reduceTransparency = UIAccessibilityIsReduceTransparencyEnabled();
    self.reduceTransparencyBackdrop.hidden = !reduceTransparency;
    self.backdropBlur.hidden = reduceTransparency;
    [self applyBackdropOpacity];
    for (UIButton *button in self.filterButtons) {
        [button setNeedsUpdateConfiguration];
    }
}

- (void)applyBackdropOpacity {
    if (UIAccessibilityIsReduceTransparencyEnabled()) {
        return;
    }
    self.backdropBlur.alpha = 0.72 + self.scrollProgress * 0.22;
    self.backdropTintView.alpha = 0.45 + self.scrollProgress * 0.35;
}

- (UIButton *)filterButtonWithTitle:(NSString *)title {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *initialConfig = [self liquidGlassConfigurationForTitle:title selected:NO];
    button.configuration = initialConfig;
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    button.layer.shadowColor = UIColor.blackColor.CGColor;
    button.layer.shadowOpacity = 0.24;
    button.layer.shadowRadius = 6.0;
    button.layer.shadowOffset = CGSizeMake(0, 2);
    __weak typeof(self) weakSelf = self;
    button.configurationUpdateHandler = ^(UIButton *sender) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) {
            return;
        }
        NSString *currentTitle = sender.configuration.title ?: title;
        sender.configuration = [self liquidGlassConfigurationForTitle:currentTitle selected:sender.selected];
        sender.accessibilityTraits = UIAccessibilityTraitButton | (sender.selected ? UIAccessibilityTraitSelected : 0);
    };
    return button;
}

- (UIButtonConfiguration *)liquidGlassConfigurationForTitle:(NSString *)title selected:(BOOL)selected {
    BOOL reduceTransparency = UIAccessibilityIsReduceTransparencyEnabled();
    UIButtonConfiguration *config;
    if (reduceTransparency) {
        config = [UIButtonConfiguration plainButtonConfiguration];
        config.background.visualEffect = nil;
        config.background.backgroundColor = selected ? SCColor.primaryGreen : SCColor.surfaceElevated;
        config.background.strokeColor = selected ? UIColor.clearColor : SCColor.hairline;
        config.background.strokeWidth = selected ? 0.0 : 1.0;
        config.baseForegroundColor = selected ? SCColor.deepBackground : SCColor.textPrimary;
    } else if (@available(iOS 26.0, *)) {
        config = selected ? [UIButtonConfiguration prominentGlassButtonConfiguration]
                          : [UIButtonConfiguration glassButtonConfiguration];
        config.baseBackgroundColor = selected ? SCColor.primaryGreen : nil;
        config.baseForegroundColor = selected ? SCColor.deepBackground : SCColor.textPrimary;
    } else {
        config = [UIButtonConfiguration plainButtonConfiguration];
        if (selected) {
            config.background.visualEffect = nil;
            config.background.backgroundColor = [SCColor.primaryGreen colorWithAlphaComponent:0.92];
            config.background.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.28];
            config.background.strokeWidth = 0.75;
            config.baseForegroundColor = SCColor.deepBackground;
        } else {
            config.background.visualEffect =
                [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
            config.background.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.42];
            config.background.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.24];
            config.background.strokeWidth = 0.75;
            config.baseForegroundColor = SCColor.textPrimary;
        }
    }
    config.title = title;
    config.contentInsets = NSDirectionalEdgeInsetsMake(7, 16, 7, 16);
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *attributes = incoming.mutableCopy;
        attributes[NSFontAttributeName] = [SCTypography scaledFontOfSize:13 weight:UIFontWeightSemibold];
        return attributes;
    };
    return config;
}

@end
