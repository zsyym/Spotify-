#import <XCTest/XCTest.h>

@interface SCAccountUITests : XCTestCase
@property (nonatomic, strong) XCUIApplication *app;
@end

@implementation SCAccountUITests

#pragma mark - Lifecycle

- (void)setUp {
    [super setUp];
    self.continueAfterFailure = NO;
    self.app = [XCUIApplication new];
    [self.app launch];
}

#pragma mark - Public Methods

- (void)testRegistrationRestoreLogoutAndLogin {
    NSString *name = [@"ui" stringByAppendingString:[NSUUID.UUID.UUIDString.lowercaseString substringToIndex:8]];
    NSString *password = [NSUUID.UUID.UUIDString.lowercaseString substringToIndex:8];
    [self tap:self.app.buttons[@"Sign up free"]];
    [self fill:self.app.textFields[@"Username"] text:name];
    [self tap:self.app.buttons[@"Show password"]];
    [self fill:self.app.textFields[@"Password"] text:password];
    [self tap:self.app.buttons[@"Hide password"]];
    [self tap:self.app.buttons[@"Create account"]];
    [self tap:self.app.alerts.buttons[@"I saved it"]];
    [self waitForHome];
    [self.app terminate];
    [self.app launch];
    [self waitForHome];
    [self tap:self.app.buttons[@"Open sidebar"]];
    [self tap:self.app.staticTexts[@"Settings and privacy"]];
    XCUIElement *logout = self.app.staticTexts[@"Log out"];
    for (NSUInteger i = 0; i < 3 && !logout.hittable; i++)
        [self.app swipeUp];
    [self tap:logout];
    [self tap:self.app.buttons[@"Log in"]];
    [self fill:self.app.textFields[@"Email or username"] text:name];
    [self fill:self.app.secureTextFields[@"Password"] text:password];
    [self tap:self.app.buttons[@"Log in"]];
    [self waitForHome];
}

#pragma mark - Private Methods

- (void)waitForHome {
    XCTAssertTrue([self.app.buttons[@"Open sidebar"] waitForExistenceWithTimeout:12]);
}

- (void)tap:(XCUIElement *)element {
    XCTAssertTrue([element waitForExistenceWithTimeout:10], @"Missing requested control");
    [element tap];
}

- (void)fill:(XCUIElement *)element text:(NSString *)text {
    [self tap:element];
    [element typeText:text];
}
@end
