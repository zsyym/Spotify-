#import "SCStateView.h"
#import <Masonry/Masonry.h>
#import "SCAnimation.h"
#import "SCColor.h"
#import "SCCornerRadius.h"
#import "SCIcon.h"
#import "SCSpacing.h"
#import "SCTypography.h"

@interface SCStateView ()

@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) UIView *iconBadge;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIButton *actionButton;

@end

@implementation SCStateView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setupUI];
        [self setupConstraints];
        [self clear];
    }
    return self;
}

#pragma mark - Public Methods

- (void)showLoadingWithMessage:(NSString *)message {
    self.hidden = NO;
    self.iconBadge.hidden = YES;
    self.spinner.hidden = NO;
    [self.spinner startAnimating];
    self.titleLabel.text = message;
    self.titleLabel.hidden = message.length == 0;
    self.subtitleLabel.hidden = YES;
    self.actionButton.hidden = YES;
}

- (void)showEmptyWithSymbol:(NSString *)symbol title:(NSString *)title subtitle:(nullable NSString *)subtitle {
    self.hidden = NO;
    [self.spinner stopAnimating];
    self.spinner.hidden = YES;
    self.iconBadge.hidden = symbol.length == 0;
    self.iconView.image = [SCIcon symbolNamed:symbol pointSize:24 weight:UIImageSymbolWeightMedium];
    self.titleLabel.text = title;
    self.titleLabel.hidden = title.length == 0;
    self.subtitleLabel.text = subtitle;
    self.subtitleLabel.hidden = subtitle.length == 0;
    self.actionButton.hidden = YES;
}

- (void)showErrorWithTitle:(NSString *)title
                  subtitle:(nullable NSString *)subtitle
               actionTitle:(nullable NSString *)actionTitle {
    self.hidden = NO;
    [self.spinner stopAnimating];
    self.spinner.hidden = YES;
    self.iconBadge.hidden = NO;
    self.iconView.image = [SCIcon symbolNamed:@"wifi.exclamationmark" pointSize:24 weight:UIImageSymbolWeightMedium];
    self.titleLabel.text = title;
    self.titleLabel.hidden = title.length == 0;
    self.subtitleLabel.text = subtitle;
    self.subtitleLabel.hidden = subtitle.length == 0;
    self.actionButton.hidden = actionTitle.length == 0;
    if (actionTitle.length) {
        UIButtonConfiguration *config = self.actionButton.configuration;
        config.title = actionTitle;
        self.actionButton.configuration = config;
    }
}

- (void)clear {
    [self.spinner stopAnimating];
    self.hidden = YES;
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = UIColor.clearColor;
    self.iconBadge = [UIView new];
    self.iconBadge.backgroundColor = SCColor.surface;
    self.iconBadge.layer.cornerRadius = 28;
    self.iconBadge.layer.borderWidth = 0.5;
    self.iconBadge.layer.borderColor = SCColor.hairline.CGColor;

    self.iconView = [UIImageView new];
    self.iconView.tintColor = SCColor.textSecondary;
    self.iconView.contentMode = UIViewContentModeScaleAspectFit;
    [self.iconBadge addSubview:self.iconView];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.color = SCColor.textSecondary;

    self.titleLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:16 weight:UIFontWeightSemibold]
                                            color:SCColor.textPrimary
                                            lines:0];
    self.titleLabel.textAlignment = NSTextAlignmentCenter;

    self.subtitleLabel = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:0];
    self.subtitleLabel.textAlignment = NSTextAlignmentCenter;

    self.actionButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.baseBackgroundColor = SCColor.primaryGreen;
    config.baseForegroundColor = SCColor.deepBackground;
    config.contentInsets = NSDirectionalEdgeInsetsMake(10, 22, 10, 22);
    config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *attrs = incoming.mutableCopy;
        attrs[NSFontAttributeName] = [SCTypography scaledFontOfSize:14 weight:UIFontWeightSemibold];
        return attrs;
    };
    self.actionButton.configuration = config;
    [self.actionButton addTarget:self action:@selector(handleAction) forControlEvents:UIControlEventTouchUpInside];

    self.stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.spinner,
        self.iconBadge,
        self.titleLabel,
        self.subtitleLabel,
        self.actionButton
    ]];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.alignment = UIStackViewAlignmentCenter;
    self.stack.spacing = SCSpacingXS;
    [self.stack setCustomSpacing:SCSpacingSM afterView:self.iconBadge];
    [self.stack setCustomSpacing:SCSpacingMD afterView:self.subtitleLabel];
    [self addSubview:self.stack];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.stack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self);
        make.leading.greaterThanOrEqualTo(self).offset(SCSpacingXL);
        make.trailing.lessThanOrEqualTo(self).offset(-SCSpacingXL);
    }];
    [self.iconBadge mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(56, 56));
    }];
    [self.iconView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.iconBadge);
    }];
}

#pragma mark - Actions

- (void)handleAction {
    [SCAnimation impactLight];
    if (self.actionHandler) {
        self.actionHandler();
    }
}

@end
