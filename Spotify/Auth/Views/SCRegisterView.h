#import <UIKit/UIKit.h>

@class SCAuthTextFieldView;

NS_ASSUME_NONNULL_BEGIN

@interface SCRegisterView : UIView

@property (nonatomic, strong, readonly) SCAuthTextFieldView *usernameField;
@property (nonatomic, strong, readonly) SCAuthTextFieldView *emailField;
@property (nonatomic, strong, readonly) SCAuthTextFieldView *passwordField;
@property (nonatomic, strong, readonly) UIButton *submitButton;
- (void)showError:(nullable NSString *)message;
- (void)setLoading:(BOOL)loading;
- (void)revealFocusedInput;
@end
NS_ASSUME_NONNULL_END
