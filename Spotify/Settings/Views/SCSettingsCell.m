#import "SCSettingsCell.h"
#import "SCMusicStyle.h"
#import "SCProfileAvatar.h"

@interface SCSettingsCell ()

@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) UIStackView *row;
@property (nonatomic, strong) UIView *iconBadge;
@property (nonatomic, strong) UIImageView *icon;
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) UILabel *detail;
@property (nonatomic, strong) UILabel *valueLabel;
@property (nonatomic, strong) UISwitch *toggle;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) UIStackView *limits;

@end

@implementation SCSettingsCell

#pragma mark - Lifecycle

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier])) {
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.valueChanged = nil;
}

#pragma mark - Public Methods

- (void)showItem:(SCSettingsItem *)item value:(id)value selected:(BOOL)selected accountLink:(BOOL)accountLink {
    self.name.text = item.name;
    self.detail.text = item.detail;
    self.detail.hidden = !item.detail.length;
    self.name.textColor = (item.kind == SCSettingUnavailable) ? SCColor.textSecondary : SCColor.textPrimary;

    BOOL isProfile = (item.kind == SCSettingProfile);
    self.icon.image =
        isProfile ? SCProfileAvatar(SCUser.current.nickname, SCUser.current.photo, 40)
                  : ([item.symbol isEqual:@"logo"] ? [UIImage imageNamed:@"SpotifyLogo"]
                                                   : (item.symbol ? [SCIcon symbolNamed:item.symbol
                                                                              pointSize:18
                                                                                 weight:UIImageSymbolWeightMedium]
                                                                  : nil));
    self.iconBadge.hidden = (self.icon.image == nil);
    self.iconBadge.backgroundColor = isProfile ? UIColor.clearColor : SCColor.surfaceElevated;
    self.iconBadge.layer.borderWidth = isProfile ? 0.0 : 0.5;

    self.toggle.hidden = item.kind != SCSettingSwitch;
    self.slider.hidden = item.kind != SCSettingSlider;
    self.limits.hidden = self.slider.hidden;
    if (!self.toggle.hidden) {
        self.toggle.on = [value boolValue];
        self.toggle.accessibilityLabel = item.name;
    }
    self.valueLabel.text = [value isKindOfClass:NSString.class] ? value : nil;
    if (!self.slider.hidden) {
        self.slider.value = [value floatValue];
        self.valueLabel.text = [self seconds];
        self.slider.accessibilityLabel = item.name;
        self.slider.accessibilityValue = self.valueLabel.text;
    }
    self.valueLabel.hidden = !self.valueLabel.text.length;
    self.accessoryType = selected
                             ? UITableViewCellAccessoryCheckmark
                             : (item.kind == SCSettingLink || accountLink ? UITableViewCellAccessoryDisclosureIndicator
                                                                          : UITableViewCellAccessoryNone);
    self.selectionStyle = (item.kind == SCSettingLink || item.kind == SCSettingChoice ||
                           item.kind == SCSettingClearArtwork || item.kind == SCSettingLogout || accountLink)
                              ? UITableViewCellSelectionStyleDefault
                              : UITableViewCellSelectionStyleNone;
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = SCColor.surface;
    self.tintColor = SCColor.primaryGreen;
    self.selectedBackgroundView = [UIView new];
    self.selectedBackgroundView.backgroundColor = SCColor.surfaceElevated;

    self.iconBadge = [UIView new];
    self.iconBadge.backgroundColor = SCColor.surfaceElevated;
    self.iconBadge.layer.cornerRadius = SCCornerRadiusMD;
    self.iconBadge.layer.borderWidth = 0.5;
    self.iconBadge.layer.borderColor = SCColor.hairline.CGColor;

    self.icon = [UIImageView new];
    self.icon.tintColor = SCColor.textSecondary;
    self.icon.contentMode = UIViewContentModeScaleAspectFit;
    [self.iconBadge addSubview:self.icon];

    self.name = [SCTypography labelWithFont:SCTypography.rowTitle color:SCColor.textPrimary lines:2];
    self.detail = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:0];
    UIStackView *labels = [[UIStackView alloc] initWithArrangedSubviews:@[ self.name, self.detail ]];
    labels.axis = UILayoutConstraintAxisVertical;
    labels.spacing = 3;

    self.valueLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:13 weight:UIFontWeightSemibold]
                                            color:SCColor.primaryGreen
                                            lines:1];
    [self.valueLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    self.toggle = [UISwitch new];
    self.toggle.onTintColor = SCColor.primaryGreen;
    [self.toggle addTarget:self action:@selector(valueChangedBy:) forControlEvents:UIControlEventValueChanged];

    self.row = [[UIStackView alloc] initWithArrangedSubviews:@[ self.iconBadge, labels, self.valueLabel, self.toggle ]];
    self.row.alignment = UIStackViewAlignmentCenter;
    self.row.spacing = SCSpacingSM;

    self.slider = [UISlider new];
    self.slider.maximumValue = 12;
    self.slider.minimumTrackTintColor = SCColor.primaryGreen;
    self.slider.maximumTrackTintColor = SCColor.surfaceHighlight;
    [self.slider addTarget:self action:@selector(valueChangedBy:) forControlEvents:UIControlEventValueChanged];

    UILabel *min = [SCTypography labelWithFont:SCTypography.tabularTime color:SCColor.textTertiary lines:1];
    UILabel *max = [SCTypography labelWithFont:SCTypography.tabularTime color:SCColor.textTertiary lines:1];
    min.text = @"Off";
    max.text = @"12s";
    self.limits = [[UIStackView alloc] initWithArrangedSubviews:@[ min, [UIView new], max ]];

    self.stack = [[UIStackView alloc] initWithArrangedSubviews:@[ self.row, self.slider, self.limits ]];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.spacing = SCSpacingXS;
    [self.contentView addSubview:self.stack];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.stack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.contentView).insets(UIEdgeInsetsMake(14, SCSpacingMD, 14, SCSpacingSM));
    }];
    [self.iconBadge mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(38, 38)).priorityHigh();
    }];
    [self.icon mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.iconBadge);
        make.size.mas_equalTo(CGSizeMake(36, 36)).priorityHigh();
    }];
}

#pragma mark - Actions

- (void)valueChangedBy:(UIControl *)control {
    NSNumber *value;
    if (control == self.slider) {
        self.slider.value = roundf(self.slider.value);
        self.valueLabel.text = [self seconds];
        self.slider.accessibilityValue = self.valueLabel.text;
        value = @((NSInteger)self.slider.value);
    } else {
        [SCAnimation selectionChanged];
        value = @(self.toggle.on);
    }
    if (self.valueChanged) {
        self.valueChanged(value);
    }
}

#pragma mark - Private Methods

- (NSString *)seconds {
    return self.slider.value < 0.5 ? @"Off" : [NSString stringWithFormat:@"%.0fs", self.slider.value];
}

@end
