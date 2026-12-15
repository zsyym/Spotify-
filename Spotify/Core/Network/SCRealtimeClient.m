#import "SCRealtimeClient.h"
#import "SCAccountClient.h"

NSNotificationName const SCRealtimeEvent = @"SCRealtimeEvent";

@interface SCRealtimeClient ()
@property (nonatomic, strong) NSURLSessionWebSocketTask *task;
@property (nonatomic, strong) NSTimer *heartbeat;
@property (nonatomic, assign, getter=isConnected) BOOL connected;
@property (nonatomic, assign) BOOL active;
@property (nonatomic, assign) NSUInteger generation;
@property (nonatomic, assign) NSUInteger delay;
@property (nonatomic, assign) NSTimeInterval offset;
@property (nonatomic, assign) NSTimeInterval lastReply;
@end

@implementation SCRealtimeClient

#pragma mark - Lifecycle

+ (instancetype)shared {
    static SCRealtimeClient *client;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        client = [self new];
        [NSNotificationCenter.defaultCenter addObserver:client
                                               selector:@selector(renewed:)
                                                   name:SCAccessRenewed
                                                 object:SCAccountClient.shared];
    });
    return client;
}

#pragma mark - Public Methods

- (void)start {
    if (self.active || !SCAccountClient.shared.user)
        return;
    self.active = YES;
    [self connect];
}

- (void)stop {
    self.active = NO;
    self.delay = 0;
    [self disconnect];
}

#pragma mark - Private Methods

- (void)renewed:(NSNotification *)notification {
    if (!self.active)
        return;
    [self disconnect];
    [self connect];
}

- (void)disconnect {
    self.generation++;
    [self.heartbeat invalidate];
    self.heartbeat = nil;
    NSURLSessionWebSocketTask *old = self.task;
    self.task = nil;
    [old cancelWithCloseCode:NSURLSessionWebSocketCloseCodeGoingAway reason:nil];
    if (self.connected) {
        self.connected = NO;
        [self emit:@"disconnected" data:@{}];
    }
}

- (void)connect {
    if (!self.active || self.task)
        return;
    NSURLSessionWebSocketTask *task = [SCAccountClient.shared openEventStream];
    if (!task) {
        [self stop];
        return;
    }
    self.task = task;
    [self read:task];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (self.task == task && !self.connected)
            [self reconnect:task];
    });
}

- (void)reconnect:(NSURLSessionWebSocketTask *)task {
    if (task != self.task || !self.active)
        return;
    [self disconnect];
    NSUInteger generation = self.generation;
    self.delay = MIN(30, MAX(1, self.delay * 2));
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, self.delay * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (generation != self.generation || !self.active)
            return;
        // A failed heartbeat may signal an expired session. Reuse HTTP token rotation.
        [SCAccountClient.shared restore:^(NSDictionary *profile, NSString *error) {
            if (generation == self.generation && self.active)
                [self connect];
        }];
    });
}

- (void)read:(NSURLSessionWebSocketTask *)task {
    [task receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message, NSError *error) {
        if (self.task != task)
            return;
        NSData *bytes = message.data ?: [message.string dataUsingEncoding:NSUTF8StringEncoding];
        NSDictionary *packet = bytes ? [NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil] : nil;
        if (error || ![packet isKindOfClass:NSDictionary.class] || ![packet[@"event"] isKindOfClass:NSString.class]) {
            [self reconnect:task];
            return;
        }
        NSString *event = packet[@"event"];
        NSDictionary *data = [packet[@"data"] isKindOfClass:NSDictionary.class] ? packet[@"data"] : @{};
        NSTimeInterval now = NSDate.date.timeIntervalSince1970;
        if ([event isEqual:@"auth.ok"] && [data[@"userId"] isEqual:SCAccountClient.shared.user[@"id"]]) {
            self.connected = YES;
            self.delay = 0;
            self.offset = [packet[@"serverTimeMs"] doubleValue] / 1000.0 - now;
            self.lastReply = now;
            [self ping];
            self.heartbeat = [NSTimer scheduledTimerWithTimeInterval:25
                                                             repeats:YES
                                                               block:^(NSTimer *timer) {
                                                                   [self ping];
                                                               }];
        } else if (!self.connected || [event isEqual:@"auth.error"]) {
            [self reconnect:task];
            return;
        } else if ([event isEqual:@"pong"]) {
            self.lastReply = now;
            double sent = [data[@"clientTimeMs"] doubleValue] / 1000;
            if (now >= sent && now - sent < 5)
                self.offset = [data[@"serverTimeMs"] doubleValue] / 1000 - (now + sent) / 2;
        }
        [self emit:event data:data];
        if (self.task == task)
            [self read:task];
    }];
}

- (void)ping {
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSURLSessionWebSocketTask *task = self.task;
    if (now - self.lastReply > 45) {
        [self reconnect:task];
        return;
    }
    NSString *json =
        [NSString stringWithFormat:@"{\"event\":\"ping\",\"data\":{\"clientTimeMs\":%lld}}", (long long)(now * 1000)];
    [task sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:json]
        completionHandler:^(NSError *error) {
            if (error)
                [self reconnect:task];
        }];
}

- (void)emit:(NSString *)event data:(NSDictionary *)data {
    [NSNotificationCenter.defaultCenter postNotificationName:SCRealtimeEvent
                                                      object:self
                                                    userInfo:@{@"event" : event, @"data" : data}];
}

#pragma mark - Getters

- (NSTimeInterval)serverTime {
    return NSDate.date.timeIntervalSince1970 + self.offset;
}
@end
