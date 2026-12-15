#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface SCRegistrationFormModel : NSObject

@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSString *email;
@property (nonatomic, copy) NSString *password;
@property (nonatomic, copy, readonly, nullable) NSString *validationMessage;
@end
NS_ASSUME_NONNULL_END
