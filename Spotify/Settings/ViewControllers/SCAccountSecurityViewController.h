#import "SCSocialTableController.h"

@interface SCAccountSecurityViewController : SCSocialTableController
+ (void)recoverFrom:(UIViewController *)host account:(NSString *)account;
@end
