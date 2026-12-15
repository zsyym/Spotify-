#import "SCAccountClient.h"
#import "SCWelcomeViewController.h"
#import "SCLoginViewController.h"
#import "SCWelcomeView.h"
#import "SCRegisterViewController.h"

@interface SCWelcomeViewController ()

@property (nonatomic, strong) SCWelcomeView *welcomeView;
@property (nonatomic, assign) BOOL hasAnimated;

@end

@implementation SCWelcomeViewController

#pragma mark - Lifecycle

- (void)loadView {
    self.welcomeView = [SCWelcomeView new];
    self.view = self.welcomeView;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self.welcomeView.loginButton addTarget:self
                                     action:@selector(openLogin)
                           forControlEvents:UIControlEventTouchUpInside];
    [self.welcomeView.signUpButton addTarget:self
                                      action:@selector(openRegistration)
                            forControlEvents:UIControlEventTouchUpInside];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.hasAnimated) {
        [self.welcomeView animateEntrance];
        self.hasAnimated = YES;
        if (SCAccountClient.shared.hasSession)
            [self restoreAccount];
    }
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

#pragma mark - Actions

- (void)openLogin {
    [self.navigationController pushViewController:[SCLoginViewController new]
                                         animated:!UIAccessibilityIsReduceMotionEnabled()];
}

- (void)openRegistration {
    [self.navigationController pushViewController:[SCRegisterViewController new]
                                         animated:!UIAccessibilityIsReduceMotionEnabled()];
}

#pragma mark - Private Methods

- (void)setRestoring:(BOOL)restoring {
    self.welcomeView.userInteractionEnabled = !restoring;
    UIButtonConfiguration *config = self.welcomeView.loginButton.configuration;
    config.showsActivityIndicator = restoring;
    config.title = restoring ? @"Signing in…" : @"Log in";
    self.welcomeView.loginButton.configuration = config;
}

- (void)restoreAccount {
    [self setRestoring:YES];
    [SCAccountClient.shared restore:^(NSDictionary *result, NSString *error) {
        [self setRestoring:NO];
        if (!error) {
            [SCAccountClient.shared enterSession];
            return;
        }
        if (!self.view.window || !SCAccountClient.shared.hasSession)
            return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Unable to restore session"
                                                                       message:error
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"Retry"
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *action) {
                                                    [self restoreAccount];
                                                }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Log out"
                                                  style:UIAlertActionStyleDestructive
                                                handler:^(UIAlertAction *action) {
                                                    [SCAccountClient.shared logout];
                                                }]];
        [self presentViewController:alert animated:YES completion:nil];
    }];
}

@end
