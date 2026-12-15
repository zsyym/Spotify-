#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSNotificationName const SCRealtimeEvent;

@interface SCRealtimeClient : NSObject
@property (class, nonatomic, readonly) SCRealtimeClient *shared;
@property (nonatomic, assign, readonly, getter=isConnected) BOOL connected;
@property (nonatomic, readonly) NSTimeInterval serverTime;

- (void)start;
- (void)stop;
@end
