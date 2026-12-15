#import "SCHomeSectionHeaderView.h"
#import "SCMusicStyle.h"

@interface SCHomeSectionHeaderView ()

@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *messageLabel;
@property (nonatomic, strong) UIButton *retryButton;
@property (nonatomic, strong) UIStackView *statusRow;
@property (nonatomic, strong) UIStackView *stack;

@end

@implementation SCHomeSectionHeaderView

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

- (void)configureTitle:(NSString *)title {
    [self configureTitle:title message:nil loading:NO allowsRetry:NO];
}

- (void)configureTitle:(NSString *)title message:(NSString *)message allowsRetry:(BOOL)allowsRetry {
    [self configureTitle:title message:message loading:NO allowsRetry:allowsRetry];
}

- (void)configureTitle:(NSString *)title
               message:(NSString *)message
               loading:(BOOL)loading
           allowsRetry:(BOOL)allowsRetry {
    self.titleLabel.text = title;
    self.messageLabel.text = message;
    self.messageLabel.hidden = message.length == 0;
    self.spinner.hidden = !loading;
    if (loading) {
        [self.spinner startAnimating];
    } else {
        [self.spinner stopAnimating];
    }
    self.retryButton.hidden = !allowsRetry;
    self.statusRow.hidden = (!loading && message.length == 0 && !allowsRetry);
}

#pragma mark - UI Setup

- (void)setupUI {
    self.titleLabel = [SCTypography labelWithFont:SCTypography.sectionTitle color:SCColor.textPrimary lines:2];
    self.titleLabel.accessibilityTraits = UIAccessibilityTraitHeader;

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.color = SCColor.textSecondary;
    self.spinner.transform = CGAffineTransformMakeScale(0.78, 0.78);
    self.spinner.hidden = YES;

    self.messageLabel = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:0];

    self.retryButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *retryConfig = [UIButtonConfiguration plainButtonConfiguration];
    retryConfig.title = @"Retry";
    retryConfig.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    retryConfig.baseForegroundColor = SCColor.primaryGreen;
    retryConfig.background.backgroundColor = [SCColor.primaryGreen colorWithAlphaComponent:0.14];
    retryConfig.contentInsets = NSDirectionalEdgeInsetsMake(4, 12, 4, 12);
    retryConfig.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *attrs = incoming.mutableCopy;
        attrs[NSFontAttributeName] = [SCTypography scaledFontOfSize:12 weight:UIFontWeightSemibold];
        return attrs;
    };
    self.retryButton.configuration = retryConfig;
    [self.retryButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.retryButton addTarget:self action:@selector(retry) forControlEvents:UIControlEventTouchUpInside];

    self.statusRow =
        [[UIStackView alloc] initWithArrangedSubviews:@[ self.spinner, self.messageLabel, self.retryButton ]];
    self.statusRow.alignment = UIStackViewAlignmentCenter;
    self.statusRow.spacing = SCSpacingXS;
    self.statusRow.hidden = YES;

    self.stack = [[UIStackView alloc] initWithArrangedSubviews:@[ self.titleLabel, self.statusRow ]];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.alignment = UIStackViewAlignmentLeading;
    self.stack.spacing = 6;
    [self addSubview:self.stack];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.stack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.equalTo(self);
        make.top.equalTo(self).offset(SCSpacingSM);
        make.bottom.equalTo(self).offset(-SCSpacingSM);
    }];
}

#pragma mark - Actions

- (void)retry {
    [SCAnimation impactLight];
    if (self.retryAction) {
        self.retryAction();
    }
}

@end
