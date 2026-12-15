#import "SCRegisterViewController.h"
#import "SCRegistrationFormModel.h"
#import "SCRegisterView.h"
#import "SCAuthTextFieldView.h"
#import "SCAccountClient.h"

@interface SCRegisterViewController () <UITextFieldDelegate>

@property (nonatomic, strong) SCRegisterView *registerView;
@property (nonatomic, strong) SCRegistrationFormModel *form;

@end

@implementation SCRegisterViewController

#pragma mark - Lifecycle

- (void)loadView {
    self.registerView = [SCRegisterView new];
    self.view = self.registerView;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.form = [SCRegistrationFormModel new];
    self.navigationItem.title = @"Create account";
    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"chevron.left"]
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(goBack)];
    if (@available(iOS 26.0, *)) {
        self.navigationItem.leftBarButtonItem.hidesSharedBackground = YES;
    }
    self.navigationItem.leftBarButtonItem.accessibilityLabel = @"Back";
    [self setupActions];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.view endEditing:YES];
    self.form.password = @"";
    self.registerView.passwordField.textField.text = @"";
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

#pragma mark - Actions

- (void)setupActions {
    for (SCAuthTextFieldView *field in
         @[ self.registerView.usernameField, self.registerView.emailField, self.registerView.passwordField ]) {
        field.textField.delegate = self;
    }
    [self.registerView.submitButton addTarget:self
                                       action:@selector(submit)
                             forControlEvents:UIControlEventTouchUpInside];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(keyboardChanged:)
                                               name:UIKeyboardDidChangeFrameNotification
                                             object:nil];
}

- (void)goBack {
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)keyboardChanged:(NSNotification *)notification {
    [self.registerView revealFocusedInput];
}

- (void)submit {
    if (!self.view.userInteractionEnabled)
        return;
    NSCharacterSet *spaces = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    self.form.username = [self.registerView.usernameField.textField.text stringByTrimmingCharactersInSet:spaces] ?: @"";
    self.form.email = [self.registerView.emailField.textField.text stringByTrimmingCharactersInSet:spaces] ?: @"";
    self.form.password = self.registerView.passwordField.textField.text ?: @"";
    [self.view endEditing:YES];
    [self.registerView showError:self.form.validationMessage];
    if (self.form.validationMessage)
        return;
    [self.registerView setLoading:YES];
    self.navigationItem.leftBarButtonItem.enabled = NO;
    self.navigationController.interactivePopGestureRecognizer.enabled = NO;
    [SCAccountClient.shared
        registerUsername:self.form.username
                   email:self.form.email
                password:self.form.password
              completion:^(NSDictionary *result, NSString *error) {
                  self.navigationItem.leftBarButtonItem.enabled = YES;
                  self.navigationController.interactivePopGestureRecognizer.enabled = YES;
                  [self.registerView setLoading:NO];
                  NSString *code = result[@"recoveryCode"];
                  if (![code isKindOfClass:NSString.class] || !code.length) {
                      [self.registerView showError:error ?: @"No recovery code returned. Try logging in."];
                      return;
                  }
                  self.form.password = @"";
                  self.registerView.passwordField.textField.text = @"";
                  NSString *message =
                      [NSString stringWithFormat:@"Save this code privately. It is shown only once.\n\n%@", code];
                  UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Recovery code"
                                                                                 message:message
                                                                          preferredStyle:UIAlertControllerStyleAlert];
                  [alert addAction:[UIAlertAction actionWithTitle:@"I saved it"
                                                            style:UIAlertActionStyleDefault
                                                          handler:^(UIAlertAction *action) {
                                                              if (error)
                                                                  [self.registerView showError:error];
                                                              else
                                                                  [SCAccountClient.shared enterSession];
                                                          }]];
                  [self presentViewController:alert animated:YES completion:nil];
              }];
}

#pragma mark - Delegate

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    if (field == self.registerView.usernameField.textField)
        [self.registerView.emailField.textField becomeFirstResponder];
    else if (field == self.registerView.emailField.textField)
        [self.registerView.passwordField.textField becomeFirstResponder];
    else
        [self submit];
    return YES;
}

- (void)textFieldDidBeginEditing:(UITextField *)field {
    [self.registerView showError:nil];
    [self.registerView revealFocusedInput];
}
@end
