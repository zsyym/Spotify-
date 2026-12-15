#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^SCAccountCompletion)(NSDictionary *_Nullable result, NSString *_Nullable errorMessage);
FOUNDATION_EXPORT NSNotificationName const SCSessionEnded;
FOUNDATION_EXPORT NSNotificationName const SCAccessRenewed;
FOUNDATION_EXPORT NSNotificationName const SCSessionStarted;

@interface SCAccountClient : NSObject

@property (class, nonatomic, readonly) SCAccountClient *shared;
@property (nonatomic, readonly) BOOL hasSession;
@property (nonatomic, copy, readonly, nullable) NSDictionary *user;

- (void)login:(NSString *)account password:(NSString *)password completion:(SCAccountCompletion)completion;
- (void)registerUsername:(NSString *)username
                   email:(NSString *)email
                password:(NSString *)password
              completion:(SCAccountCompletion)completion;
- (void)restore:(SCAccountCompletion)completion;
- (void)enterSession;
- (void)securityAction:(NSString *)action body:(NSDictionary *)body completion:(SCAccountCompletion)completion;
- (void)logout;
- (nullable NSURLSessionWebSocketTask *)openEventStream;
- (void)authorizedRequest:(NSString *)path
                   method:(NSString *)method
                     body:(nullable NSDictionary *)body
               completion:(SCAccountCompletion)completion;
- (void)saveNickname:(NSString *)nickname
              avatar:(nullable NSData *)jpeg
        changeAvatar:(BOOL)change
          completion:(SCAccountCompletion)completion;
- (void)loadAvatar:(void (^)(NSData *data))completion;
@end
NS_ASSUME_NONNULL_END
