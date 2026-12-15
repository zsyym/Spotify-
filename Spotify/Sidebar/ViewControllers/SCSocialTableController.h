#import <UIKit/UIKit.h>
#import "SCListeningSession.h"
#import "SCRealtimeClient.h"

@interface SCSocialRow : NSObject
+ (instancetype)title:(NSString *)title
               detail:(NSString *)detail
               symbol:(NSString *)symbol
               action:(dispatch_block_t)action;
@end

@interface SCSocialTableController : UITableViewController
- (void)display:(NSArray<NSArray<SCSocialRow *> *> *)sections headers:(NSArray<NSString *> *)headers;
- (void)reload;
- (void)event:(NSString *)event data:(NSDictionary *)data;
- (void)showError:(NSString *)message;
- (void)ask:(NSString *)title placeholder:(NSString *)placeholder submit:(void (^)(NSString *text))submit;
- (void)presentMenu:(UIAlertController *)menu;
- (void)join:(NSDictionary *)params create:(BOOL)create;
@end
