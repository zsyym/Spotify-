//
//  SCNetworkClient.m
//  Spotify
//
//  Created by MacBook Air on 2026/11/25.
//

#import "SCNetworkClient.h"

#import <AFNetworking/AFNetworking.h>
#import <TargetConditionals.h>
NS_ASSUME_NONNULL_BEGIN

static NSTimeInterval const SCRequestTimeout = 15.0;

@interface SCNetworkClient ()

+ (AFHTTPSessionManager *)sharedSessionManager;
+ (nullable NSHTTPURLResponse *)HTTPResponseForTask:(nullable NSURLSessionDataTask *)task;

@end

@implementation SCNetworkClient

#pragma mark - Public Methods
+ (nullable NSURLSessionTask *)GET:(NSString *)path
                        parameters:(nullable NSDictionary<NSString *, id> *)parameters
                           success:(SCNetworkSuccessBlock)success
                           failure:(SCNetworkFailureBlock)failure {
#if DEBUG
    NSString *configuredURL = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"SCAPIBaseURL"];
    if ([[NSURL URLWithString:configuredURL].host isEqualToString:@"configure-local-api.invalid"]) {
        NSLog(@"[SCNetwork] Device API missing: copy Config/Local.xcconfig.example to Local.xcconfig and set the Mac "
              @"IP.");
        NSError *error =
            [NSError errorWithDomain:@"SCNetworkConfigurationErrorDomain"
                                code:1
                            userInfo:@{NSLocalizedDescriptionKey : @"Configure the Mac IP in Config/Local.xcconfig."}];
        dispatch_async(dispatch_get_main_queue(), ^{
            failure(nil, error);
        });
        return nil;
    }
#endif
    return [[self sharedSessionManager] GET:path
        parameters:parameters
        headers:nil
        progress:nil
        success:^(NSURLSessionDataTask *_Nonnull task, id _Nullable responseObject) {
#if DEBUG
            NSLog(@"[SCNetwork] HTTP status=%ld", (long)[self HTTPResponseForTask:task].statusCode);
#endif
            success([self HTTPResponseForTask:task], responseObject);
        }
        failure:^(NSURLSessionDataTask *_Nullable task, NSError *_Nonnull error) {
#if DEBUG
            NSString *reason = @"HTTP status, JSON decoding or transport failure";
            if ([error.domain isEqualToString:NSURLErrorDomain]) {
                switch (error.code) {
                    case NSURLErrorAppTransportSecurityRequiresSecureConnection:
                        reason = @"ATS rejected insecure transport";
                        break;
                    case NSURLErrorCannotFindHost:
                    case NSURLErrorDNSLookupFailed:
                        reason = @"DNS resolution failed";
                        break;
                    case NSURLErrorCannotConnectToHost:
                        reason = @"TCP connection failed; check listener, firewall and network permission";
                        break;
                    case NSURLErrorNotConnectedToInternet:
                        reason = @"Network unavailable; check local network permission and interface";
                        break;
                    case NSURLErrorTimedOut:
                        reason = @"Request timed out; check routing, AP isolation and upstream";
                        break;
                    case NSURLErrorCancelled:
                        reason = @"Request cancelled";
                        break;
                    default:
                        reason = @"URL loading failed; inspect numeric error code";
                        break;
                }
            }
            // Do not log localizedDescription/userInfo: they can contain URLs and sensitive parameters.
            NSLog(@"[SCNetwork] HTTP status=%ld errorDomain=%@ errorCode=%ld reason=%@",
                  (long)[self HTTPResponseForTask:task].statusCode,
                  error.domain,
                  (long)error.code,
                  reason);
#endif
            failure([self HTTPResponseForTask:task], error);
        }];
}

#pragma mark - Private Methods

+ (AFHTTPSessionManager *)sharedSessionManager {
    static AFHTTPSessionManager *manager;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *baseURLString = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"SCAPIBaseURL"];
        NSURL *baseURL = [NSURL URLWithString:baseURLString];
        NSAssert(baseURL.host.length > 0 && [baseURLString hasSuffix:@"/"], @"Invalid SCAPIBaseURL configuration");
#if !DEBUG
        if (![baseURL.scheme.lowercaseString isEqualToString:@"https"]) {
            [NSException raise:NSInternalInconsistencyException format:@"Release API requires HTTPS."];
        }
#endif
        NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration defaultSessionConfiguration];
        // API responses may contain short-lived signed media addresses.
        configuration.URLCache = nil;
        configuration.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        configuration.HTTPShouldSetCookies = NO;
        configuration.HTTPCookieStorage = nil;
        manager = [[AFHTTPSessionManager alloc] initWithBaseURL:baseURL sessionConfiguration:configuration];
        AFHTTPRequestSerializer *requestSerializer = [AFHTTPRequestSerializer serializer];
        requestSerializer.timeoutInterval = SCRequestTimeout;
        [requestSerializer setValue:@"application/json" forHTTPHeaderField:@"Accept"];
        manager.requestSerializer = requestSerializer;
        manager.responseSerializer = [AFJSONResponseSerializer serializer];
        manager.completionQueue = dispatch_get_main_queue();
    });
    return manager;
}
+ (nullable NSHTTPURLResponse *)HTTPResponseForTask:(nullable NSURLSessionDataTask *)task {
    NSURLResponse *response = task.response;
    if ([response isKindOfClass:NSHTTPURLResponse.class]) {
        return (NSHTTPURLResponse *)response;
    }
    return nil;
}

@end

NS_ASSUME_NONNULL_END
