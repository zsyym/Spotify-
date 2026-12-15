#import <Foundation/Foundation.h>

@interface SCRealtimeProbe : NSObject
- (void)runWithCompletion:(void (^)(NSString *result))completion;
@end
