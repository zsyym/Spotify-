#import "SCHomeHeaderView.h"
#import "SCMusicStyle.h"
#import "SCProfileAvatar.h"

@interface SCHomeHeaderView ()

@property (nonatomic, strong) UIVisualEffectView *backdropBlur;
@property (nonatomic, strong) UIView *backdropTintView;
@property (nonatomic, strong) UIView *bottomDivider;
@property (nonatomic, strong) UIButton *avatarButton;
@property (nonatomic, strong) UILabel *greetingLabel;
@property (nonatomic, strong) UIScrollView *filterScrollView;
@property (nonatomic, strong) UIStackView *filterStack;
@property (nonatomic, strong) NSArray<UIButton *> *filterButtons;
@property (nonatomic, copy, readwrite) NSString *selectedFilter;

@end

@implementation SCHomeHeaderView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) {
        return nil;
    }
    [self setupUI];
    [self setupConstraints];
    return self;
}

#pragma mark - Public Methods

- (void)updateScrollProgress:(CGFloat)progress {
    CGFloat clamped = MAX(0.0, MIN(1.0, progress));
    self.backdropBlur.alpha = clamped * 0.78;
    self.backdropTintView.alpha = clamped;
    self.bottomDivider.alpha = clamped * 0.45;
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = UIColor.clearColor;
    self.selectedFilter = @"All";

    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
    self.backdropBlur = [[UIVisualEffectView alloc] initWithEffect:blur];
    self.backdropBlur.alpha = 0.0;
    self.backdropBlur.userInteractionEnabled = NO;
    [self addSubview:self.backdropBlur];

    self.backdropTintView = [UIView new];
    self.backdropTintView.backgroundColor = [SCColor.background colorWithAlphaComponent:0.52];
    self.backdropTintView.alpha = 0.0;
    self.backdropTintView.userInteractionEnabled = NO;
    [self addSubview:self.backdropTintView];

    self.bottomDivider = [UIView new];
    self.bottomDivider.backgroundColor = SCColor.hairline;
    self.bottomDivider.alpha = 0.0;
    self.bottomDivider.userInteractionEnabled = NO;
    [self addSubview:self.bottomDivider];

    self.avatarButton = [SCProfileAvatarButton new];
    self.avatarButton.accessibilityLabel = @"Open sidebar";
    [self.avatarButton addTarget:self action:@selector(showProfile) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.avatarButton];

    self.greetingLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:26
                                                                             weight:UIFontWeightBold
                                                                          textStyle:UIFontTextStyleTitle1]
                                               color:SCColor.textPrimary
                                               lines:1];
    self.greetingLabel.text = [self currentGreeting];
    self.greetingLabel.accessibilityTraits = UIAccessibilityTraitHeader;
    self.greetingLabel.adjustsFontSizeToFitWidth = YES;
    self.greetingLabel.minimumScaleFactor = 0.8;
    [self addSubview:self.greetingLabel];

    self.filterScrollView = [UIScrollView new];
    self.filterScrollView.showsHorizontalScrollIndicator = NO;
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
        make.edges.equalTo(self);
    }];
    [self.backdropTintView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self);
    }];
    [self.bottomDivider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.bottom.equalTo(self);
        make.height.mas_equalTo(0.5);
    }];
    [self.avatarButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.mas_safeAreaLayoutGuideTop).offset(SCSpacingXS);
        make.leading.equalTo(self).offset(SCPageHorizontalMargin);
        make.size.mas_equalTo(CGSizeMake(36, 36));
    }];
    [self.greetingLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.avatarButton.mas_trailing).offset(SCSpacingSM);
        make.trailing.equalTo(self).offset(-SCPageHorizontalMargin);
        make.centerY.equalTo(self.avatarButton);
    }];
    [self.filterScrollView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.avatarButton.mas_bottom).offset(SCSpacingSM);
        make.leading.trailing.equalTo(self);
        make.height.mas_equalTo(36);
        make.bottom.equalTo(self).offset(-SCSpacingXS);
    }];
    [self.filterStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(SCGuideAttribute(self.filterScrollView.contentLayoutGuide, NSLayoutAttributeLeading))
            .offset(SCPageHorizontalMargin);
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

#pragma mark - Private Methods

- (UIButton *)filterButtonWithTitle:(NSString *)title {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *configuration = [UIButtonConfiguration plainButtonConfiguration];
    configuration.title = title;
    configuration.contentInsets = NSDirectionalEdgeInsetsMake(7, 16, 7, 16);
    configuration.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    button.configuration = configuration;
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    button.configurationUpdateHandler = ^(UIButton *sender) {
        UIButtonConfiguration *config = sender.configuration;
        config.background.backgroundColor =
            sender.selected ? SCColor.primaryGreen : [SCColor.surface colorWithAlphaComponent:0.75];
        config.background.strokeColor =
            sender.selected ? UIColor.clearColor : [SCColor.hairline colorWithAlphaComponent:0.7];
        config.background.strokeWidth = sender.selected ? 0.0 : 0.75;
        config.baseForegroundColor = sender.selected ? SCColor.deepBackground : SCColor.textPrimary;
        config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
            NSMutableDictionary *attributes = incoming.mutableCopy;
            attributes[NSFontAttributeName] = [SCTypography scaledFontOfSize:13 weight:UIFontWeightSemibold];
            return attributes;
        };
        sender.configuration = config;
        sender.accessibilityTraits = UIAccessibilityTraitButton | (sender.selected ? UIAccessibilityTraitSelected : 0);
    };
    return button;
}

- (NSString *)currentGreeting {
    NSInteger hour = [[NSCalendar currentCalendar] component:NSCalendarUnitHour fromDate:[NSDate date]];
    if (hour >= 5 && hour < 12) {
        return @"Good morning";
    }
    if (hour >= 12 && hour < 18) {
        return @"Good afternoon";
    }
    return @"Good evening";
}

@end
