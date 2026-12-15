#import "SCAccountSecurityViewController.h"
#import "SCAccountClient.h"

@implementation SCAccountSecurityViewController

#pragma mark - Public Methods

+ (void)recoverFrom:(UIViewController *)host account:(NSString *)account {
    [self prompt:host
           title:@"Reset password"
         message:@"Enter your username or email."
          fields:@[ @"Account" ]
         initial:account
          submit:^(NSArray *values) {
              NSString *name = values.firstObject;
              [SCAccountClient.shared
                  securityAction:@"recovery-options"
                            body:@{@"account" : name}
                      completion:^(NSDictionary *result, NSString *error) {
                          if (error || (![result[@"hasSecurityQuestion"] boolValue] &&
                                        ![result[@"hasRecoveryCode"] boolValue])) {
                              [self inform:host message:error ?: @"No recovery method available. Check your account."];
                              return;
                          }
                          UIAlertController *choice =
                              [UIAlertController alertControllerWithTitle:@"Verify your account"
                                                                  message:nil
                                                           preferredStyle:UIAlertControllerStyleAlert];
                          for (NSString *key in @[ @"recoveryCode", @"securityAnswer" ]) {
                              BOOL code = [key isEqual:@"recoveryCode"];
                              if (![result[code ? @"hasRecoveryCode" : @"hasSecurityQuestion"] boolValue])
                                  continue;
                              [choice addAction:[UIAlertAction
                                                    actionWithTitle:code ? @"Recovery code" : @"Security question"
                                                              style:UIAlertActionStyleDefault
                                                            handler:^(UIAlertAction *action) {
                                                                [self prompt:host
                                                                       title:code ? @"Recovery code"
                                                                                  : result[@"securityQuestion"]
                                                                     message:@"Resetting signs out every device."
                                                                      fields:@[
                                                                          code ? @"Recovery code" : @"Answer",
                                                                          @"New password",
                                                                          @"Confirm password"
                                                                      ]
                                                                     initial:nil
                                                                      submit:^(NSArray *input) {
                                                                          [self perform:@"reset-password"
                                                                                   host:host
                                                                                   body:@{
                                                                                       @"account" : name,
                                                                                       key : input[0],
                                                                                       @"newPassword" : input[1]
                                                                                   }];
                                                                      }];
                                                            }]];
                          }
                          [choice addAction:[UIAlertAction actionWithTitle:@"Cancel"
                                                                     style:UIAlertActionStyleCancel
                                                                   handler:nil]];
                          [host presentViewController:choice animated:YES completion:nil];
                      }];
          }];
}

- (void)reload {
    self.title = @"Account security";
    if (!SCAccountClient.shared.hasSession) {
        [self display:@[ @[ [SCSocialRow title:@"Sign in to manage security" detail:nil symbol:@"lock" action:nil] ] ]
              headers:@[ @"" ]];
        return;
    }
    __weak typeof(self) weakSelf = self;
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *name in
         @[ @"Change password", @"Set security question", @"Replace recovery code", @"Sign out everywhere" ]) {
        [rows addObject:[SCSocialRow title:name
                                    detail:nil
                                    symbol:@"lock"
                                    action:^{
                                        [weakSelf choose:name];
                                    }]];
    }
    [self display:@[ rows ] headers:@[ @"" ]];
}

#pragma mark - Actions

- (void)choose:(NSString *)name {
    if ([name isEqual:@"Change password"]) {
        [self.class prompt:self
                     title:name
                   message:@"Changing your password signs out every device."
                    fields:@[ @"Current password", @"New password", @"Confirm password" ]
                   initial:nil
                    submit:^(NSArray *v) {
                        [self.class perform:@"change-password"
                                       host:self
                                       body:@{@"oldPassword" : v[0], @"newPassword" : v[1]}];
                    }];
    } else if ([name isEqual:@"Set security question"]) {
        [self.class prompt:self
                     title:name
                   message:@"Choose an answer others cannot guess."
                    fields:@[ @"Current password", @"Question", @"Answer" ]
                   initial:nil
                    submit:^(NSArray *v) {
                        [self.class perform:@"security-question"
                                       host:self
                                       body:@{
                                           @"password" : v[0],
                                           @"securityQuestion" : v[1],
                                           @"securityAnswer" : v[2]
                                       }];
                    }];
    } else {
        BOOL logout = [name isEqual:@"Sign out everywhere"];
        [self.class prompt:self
                     title:name
                   message:logout ? @"All devices including this one will be signed out."
                                  : @"Your old recovery code will stop working."
                    fields:@[]
                   initial:nil
                    submit:^(NSArray *v) {
                        [self.class perform:logout ? @"logout-all" : @"recovery-code/reset" host:self body:@{}];
                    }];
    }
}

#pragma mark - Private Methods

+ (void)perform:(NSString *)action host:(UIViewController *)host body:(NSDictionary *)body {
    UIWindow *window = host.view.window;
    [SCAccountClient.shared
        securityAction:action
                  body:body
            completion:^(NSDictionary *result, NSString *error) {
                NSString *code = result[@"recoveryCode"];
                NSString *message = @"Security question saved.";
                if (code.length)
                    message =
                        [@"Save your new recovery code now. It is shown only once.\n\n" stringByAppendingString:code];
                else if ([action isEqual:@"logout-all"])
                    message = @"Signed out on all devices.";
                else if (![action isEqual:@"security-question"])
                    message = @"Recovery code unavailable. Sign in to replace it.";
                [self inform:host.view.window ? host : window.rootViewController message:error ?: message];
            }];
}

+ (void)inform:(UIViewController *)host message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Account security"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [host presentViewController:alert animated:YES completion:nil];
}

+ (void)prompt:(UIViewController *)host
         title:(NSString *)title
       message:(NSString *)message
        fields:(NSArray *)fields
       initial:(NSString *)initial
        submit:(void (^)(NSArray *))submit {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    for (NSString *label in fields) {
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.placeholder = label;
            field.text = initial;
            field.autocorrectionType = UITextAutocorrectionTypeNo;
            field.autocapitalizationType = UITextAutocapitalizationTypeNone;
            field.secureTextEntry = ![label isEqual:@"Account"] && ![label isEqual:@"Question"];
        }];
    }
    __weak UIAlertController *weakAlert = alert;
    [alert
        addAction:[UIAlertAction
                      actionWithTitle:@"Continue"
                                style:fields.count ? UIAlertActionStyleDefault : UIAlertActionStyleDestructive
                              handler:^(UIAlertAction *action) {
                                  NSMutableArray *values = [NSMutableArray array];
                                  for (UITextField *field in weakAlert.textFields) {
                                      if (!field.text.length) {
                                          [self inform:host message:@"Complete all fields."];
                                          return;
                                      }
                                      [values addObject:field.text];
                                  }
                                  if ([fields.lastObject isEqual:@"Confirm password"]) {
                                      NSUInteger length =
                                          [values[1] lengthOfBytesUsingEncoding:NSUTF32LittleEndianStringEncoding] / 4;
                                      if (length < 6 || length > 128 || ![values[1] isEqual:values[2]]) {
                                          [self inform:host
                                               message:@"Use 6–128 characters and enter the same new password twice."];
                                          return;
                                      }
                                  }
                                  submit(values);
                              }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [host presentViewController:alert animated:YES completion:nil];
}
@end
