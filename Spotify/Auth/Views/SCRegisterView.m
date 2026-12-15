#import "SCRegisterView.h"
#import "SCAuthTextFieldView.h"

#import "SCAuthStyle.h"

@interface SCRegisterView ()

@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *contentView;
@property (nonatomic, strong) UIStackView *formStack;
@property (nonatomic, strong) UILabel *errorLabel;
@end

@implementation SCRegisterView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame]))
        return nil;
    [self setupUI];
    [self setupConstraints];
    return self;
}

#pragma mark - Public Methods

- (void)showError:(NSString *)message {
    self.errorLabel.text = message;
    self.errorLabel.hidden = !message.length;
    if (message.length)
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, message);
}

- (void)setLoading:(BOOL)loading {
    self.userInteractionEnabled = !loading;
    UIButtonConfiguration *config = self.submitButton.configuration;
    config.showsActivityIndicator = loading;
    config.title = loading ? @"Creating…" : @"Create account";
    self.submitButton.configuration = config;
}

- (void)revealFocusedInput {
    for (SCAuthTextFieldView *field in @[ self.usernameField, self.emailField, self.passwordField ]) {
        if (field.textField.isFirstResponder) {
            [self layoutIfNeeded];
            [self.scrollView scrollRectToVisible:[field convertRect:field.bounds toView:self.scrollView] animated:NO];
        }
    }
}
#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = SCAuthColor(SCColorBackground);
    self.scrollView = [UIScrollView new];
    self.scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    self.scrollView.alwaysBounceVertical = YES;
    [self addSubview:self.scrollView];
    self.contentView = [UIView new];
    [self.scrollView addSubview:self.contentView];

    _usernameField = [[SCAuthTextFieldView alloc] initWithTitle:@"Username" password:NO];
    _emailField = [[SCAuthTextFieldView alloc] initWithTitle:@"Email (optional)" password:NO];
    _emailField.textField.keyboardType = UIKeyboardTypeEmailAddress;
    _emailField.textField.enablesReturnKeyAutomatically = NO;
    _emailField.textField.textContentType = UITextContentTypeEmailAddress;
    _passwordField = [[SCAuthTextFieldView alloc] initWithTitle:@"Password" password:YES];
    _passwordField.textField.textContentType = UITextContentTypeNewPassword;
    UILabel *hint = SCAuthLabel(
        @"Create a separate SpotifyServer account. Don’t use your Spotify password.", 15, UIFontWeightRegular);
    hint.textColor = SCAuthColor(0xB3B3B3);
    self.errorLabel = SCAuthLabel(@"", 14, UIFontWeightRegular);
    self.errorLabel.textColor = SCAuthColor(0xF15E6C);
    self.errorLabel.hidden = YES;
    _submitButton = SCAuthButton(@"Create account", YES);
    self.formStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        hint,
        _usernameField,
        _emailField,
        _passwordField,
        self.errorLabel,
        _submitButton
    ]];
    self.formStack.axis = UILayoutConstraintAxisVertical;
    self.formStack.spacing = 18;
    [self.contentView addSubview:self.formStack];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.scrollView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.mas_safeAreaLayoutGuideTop);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight);
        make.bottom.equalTo(SCAuthGuideAttribute(self.keyboardLayoutGuide, NSLayoutAttributeTop));
    }];
    [self.contentView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(SCAuthGuideAttribute(self.scrollView.contentLayoutGuide, NSLayoutAttributeLeading));
        make.trailing.equalTo(SCAuthGuideAttribute(self.scrollView.contentLayoutGuide, NSLayoutAttributeTrailing));
        make.top.equalTo(SCAuthGuideAttribute(self.scrollView.contentLayoutGuide, NSLayoutAttributeTop));
        make.bottom.equalTo(SCAuthGuideAttribute(self.scrollView.contentLayoutGuide, NSLayoutAttributeBottom));
        make.width.equalTo(SCAuthGuideAttribute(self.scrollView.frameLayoutGuide, NSLayoutAttributeWidth));
    }];
    [self.formStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.contentView).offset(20);
        make.centerX.equalTo(self.contentView);
        make.bottom.equalTo(self.contentView).offset(-32);
        make.width.equalTo(self.contentView).offset(-48).priorityHigh();
        make.width.lessThanOrEqualTo(@440);
    }];

    [self.submitButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.greaterThanOrEqualTo(@56);
    }];
}
@end
