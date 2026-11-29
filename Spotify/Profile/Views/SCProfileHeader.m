#import "SCProfileHeader.h"
#import "SCPlayerStyle.h"
#import "SCProfileAvatar.h"

@interface SCProfileHeader ()

@property (nonatomic, strong) UIView *avatarShadow;
@property (nonatomic, strong) UIImageView *avatar;
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) UILabel *stats;
@property (nonatomic, strong) UIStackView *stack;

@end

@implementation SCProfileHeader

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
    self.avatarShadow.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:self.avatarShadow.bounds].CGPath;
    [CATransaction commit];
}

#pragma mark - Public Methods

- (void)showFollowingCount:(NSUInteger)count {
    self.avatar.image = SCProfileAvatar(SCUser.current.nickname, SCUser.current.photo, 108);
    self.name.text = SCUser.current.nickname;
    self.stats.text = [NSString stringWithFormat:@"0 followers · %lu following", (unsigned long)count];
}

#pragma mark - UI Setup

- (void)setupUI {
    [SCGradient applyThreeStopAmbientGradientToLayer:(CAGradientLayer *)self.layer
                                            topColor:[SCColor colorWithHex:0x4A3A2E]
                                         bottomColor:SCColor.background
                                            animated:NO];

    self.avatarShadow = [UIView new];
    self.avatarShadow.layer.shadowColor = UIColor.blackColor.CGColor;
    self.avatarShadow.layer.shadowOpacity = 0.45;
    self.avatarShadow.layer.shadowRadius = 18;
    self.avatarShadow.layer.shadowOffset = CGSizeMake(0, 10);

    self.avatar = [UIImageView new];
    self.avatar.layer.cornerRadius = 54;
    self.avatar.layer.borderWidth = 1.0;
    self.avatar.layer.borderColor = SCColor.glassBorder.CGColor;
    self.avatar.clipsToBounds = YES;
    [self.avatarShadow addSubview:self.avatar];

    UILabel *tag = [SCTypography labelWithFont:SCTypography.micro color:SCColor.textTertiary lines:1];
    tag.attributedText = [[NSAttributedString alloc]
        initWithString:@"PROFILE"
            attributes:@{
                NSFontAttributeName : [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold],
                NSForegroundColorAttributeName : SCColor.textTertiary,
                NSKernAttributeName : @1.2
            }];

    self.name = [SCTypography labelWithFont:SCTypography.pageTitle color:SCColor.textPrimary lines:1];
    self.name.textAlignment = NSTextAlignmentCenter;

    self.stats = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:1];

    _editButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *editConfig = [UIButtonConfiguration plainButtonConfiguration];
    editConfig.title = @"Edit profile";
    editConfig.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    editConfig.baseForegroundColor = SCColor.textPrimary;
    editConfig.background.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    editConfig.background.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.24];
    editConfig.background.strokeWidth = 0.75;
    editConfig.contentInsets = NSDirectionalEdgeInsetsMake(8, 18, 8, 18);
    editConfig.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *attrs = incoming.mutableCopy;
        attrs[NSFontAttributeName] = [SCTypography scaledFontOfSize:13 weight:UIFontWeightSemibold];
        return attrs;
    };
    _editButton.configuration = editConfig;

    _shareButton = [SCIcon glassCircleButtonWithSymbol:@"square.and.arrow.up"
                                             pointSize:15
                                    accessibilityLabel:@"Share profile"];
    _moreButton = [SCIcon glassCircleButtonWithSymbol:@"ellipsis"
                                            pointSize:15
                                   accessibilityLabel:@"More profile options"];

    UIStackView *actions = [[UIStackView alloc] initWithArrangedSubviews:@[ _editButton, _shareButton, _moreButton ]];
    actions.alignment = UIStackViewAlignmentCenter;
    actions.spacing = SCSpacingSM;

    self.stack =
        [[UIStackView alloc] initWithArrangedSubviews:@[ self.avatarShadow, tag, self.name, self.stats, actions ]];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.alignment = UIStackViewAlignmentCenter;
    self.stack.spacing = 6;
    [self.stack setCustomSpacing:SCSpacingSM afterView:self.avatarShadow];
    [self.stack setCustomSpacing:SCSpacingMD afterView:self.stats];
    [self.contentView addSubview:self.stack];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.avatarShadow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(108, 108));
    }];
    [self.avatar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.avatarShadow);
    }];
    [self.stack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.contentView);
        make.bottom.equalTo(self.contentView).offset(-SCSpacingLG);
        make.width.equalTo(self.contentView).offset(-SCSpacingXXL);
    }];
    [self.editButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(36);
    }];
    for (UIButton *button in @[ self.shareButton, self.moreButton ]) {
        [button mas_makeConstraints:^(MASConstraintMaker *make) {
            make.size.mas_equalTo(CGSizeMake(36, 36));
        }];
    }
}

@end
