#import "SCAccountClient.h"
#import <Security/Security.h>

NSNotificationName const SCSessionStarted = @"SCSessionStarted";
NSNotificationName const SCAccessRenewed = @"SCAccessRenewed";
NSNotificationName const SCSessionEnded = @"SCSessionEnded";

typedef void (^SCServerReply)(NSDictionary *result, NSInteger status);

@interface SCAccountClient () <NSURLSessionTaskDelegate>
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, copy) NSURL *origin;
@property (nonatomic, copy) NSString *accessToken;
@property (nonatomic, copy) NSString *refreshToken;
@property (nonatomic, copy) NSDictionary *user;
@property (nonatomic, assign) NSUInteger generation;
@property (nonatomic, strong) NSMutableArray<SCServerReply> *refreshWaiters;
@end

@implementation SCAccountClient

#pragma mark - Lifecycle

+ (instancetype)shared {
    static SCAccountClient *client;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        client = [self new];
    });
    return client;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSString *base = [NSBundle.mainBundle objectForInfoDictionaryKey:@"SCServerBaseURL"];
        NSURL *url = [NSURL URLWithString:base ?: @""];
        BOOL allowed = [url.scheme isEqual:@"https"];
#if DEBUG
        allowed |= [url.scheme isEqual:@"http"];
#endif
        if (allowed && url.host.length && ![url.host hasSuffix:@".invalid"] && !url.user && !url.password &&
            !url.query && !url.fragment) {
            _origin = url;
            NSMutableDictionary *query = self.tokenQuery;
            query[(__bridge id)kSecReturnData] = @YES;
            CFTypeRef value = NULL;
            if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &value) == errSecSuccess) {
                _refreshToken = [[NSString alloc] initWithData:CFBridgingRelease(value) encoding:NSUTF8StringEncoding];
            }
        }
        NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.timeoutIntervalForRequest = 15;
        config.URLCache = nil;
        config.HTTPShouldSetCookies = NO;
        _session = [NSURLSession sessionWithConfiguration:config
                                                 delegate:self
                                            delegateQueue:NSOperationQueue.mainQueue];
        _refreshWaiters = [NSMutableArray new];
    }
    return self;
}

#pragma mark - Public Methods

- (void)login:(NSString *)account password:(NSString *)password completion:(SCAccountCompletion)completion {
    [self authenticate:@"login"
                  body:@{@"account" : account, @"password" : password, @"deviceName" : @"iOS"}
            completion:completion];
}

- (void)registerUsername:(NSString *)username
                   email:(NSString *)email
                password:(NSString *)password
              completion:(SCAccountCompletion)completion {
    [self authenticate:@"register"
                  body:@{@"username" : username, @"email" : email, @"password" : password, @"deviceName" : @"iOS"}
            completion:completion];
}

- (void)restore:(SCAccountCompletion)completion {
    [self authorizedRequest:@"api/users/me"
                     method:@"GET"
                       body:nil
                 completion:^(NSDictionary *result, NSString *error) {
                     if ([result[@"user"] isKindOfClass:NSDictionary.class] &&
                         [result[@"user"][@"username"] isKindOfClass:NSString.class]) {
                         self.user = result[@"user"];
                         completion(result, nil);
                     } else {
                         completion(nil, error ?: @"Invalid account response.");
                     }
                 }];
}

- (void)enterSession {
    if (self.user && self.hasSession)
        [NSNotificationCenter.defaultCenter postNotificationName:SCSessionStarted object:self];
}

- (NSURLSessionWebSocketTask *)openEventStream {
    if (!self.accessToken.length || !self.user)
        return nil;
    NSURLComponents *url = [NSURLComponents componentsWithURL:[self.origin URLByAppendingPathComponent:@"ws"]
                                      resolvingAgainstBaseURL:YES];
    url.scheme = [url.scheme isEqual:@"https"] ? @"wss" : @"ws";
    NSURLSessionWebSocketTask *task = [self.session webSocketTaskWithURL:url.URL];
    task.maximumMessageSize = 1024 * 1024;
    [task resume];
    NSDictionary *auth = @{@"event" : @"auth", @"data" : @{@"token" : self.accessToken}};
    NSData *data = [NSJSONSerialization dataWithJSONObject:auth options:0 error:nil];
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    [task sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:json]
        completionHandler:^(NSError *error) {
            if (error)
                [task cancel];
        }];
    return task;
}

- (void)securityAction:(NSString *)action body:(NSDictionary *)body completion:(SCAccountCompletion)completion {
    NSUInteger generation = self.generation;
    BOOL options = [action isEqual:@"recovery-options"];
    BOOL reset = [action isEqual:@"reset-password"];
    NSString *path = [@"api/auth/" stringByAppendingString:action];
    if (options || reset) {
        if (options) {
            NSString *account = [body[@"account"]
                stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
            path = [path stringByAppendingFormat:@"?account=%@", account];
        }
        [self request:path
               method:options ? @"GET" : @"POST"
                 body:options ? nil : body
               bearer:nil
                reply:^(NSDictionary *result, NSInteger status) {
                    if (generation == self.generation)
                        completion(
                            result,
                            status == 401 ? @"Check your recovery code or answer." : [self messageForStatus:status]);
                }];
        return;
    }
    if (![@[ @"change-password", @"logout-all", @"security-question", @"recovery-code/reset" ] containsObject:action]) {
        completion(nil, @"Unknown security action.");
        return;
    }
    // Verify and refresh the session separately. An incorrect current password also returns 401.
    [self restore:^(NSDictionary *user, NSString *error) {
        if (generation != self.generation)
            return;
        if (error) {
            completion(nil, error);
            return;
        }
        [self request:path
               method:[action isEqual:@"security-question"] ? @"PUT" : @"POST"
                 body:body
               bearer:self.accessToken
                reply:^(NSDictionary *result, NSInteger status) {
                    if (generation != self.generation)
                        return;
                    if (status == 200 && ([action isEqual:@"change-password"] || [action isEqual:@"logout-all"]))
                        [self clearSession];
                    completion(result,
                               status == 401 ? @"Check your current password or sign in again."
                                             : [self messageForStatus:status]);
                }];
    }];
}

- (void)logout {
    NSString *token = self.refreshToken;
    [self clearSession];
    if (token.length) {
        [self request:@"api/auth/logout"
               method:@"POST"
                 body:@{@"refreshToken" : token}
               bearer:nil
                reply:^(NSDictionary *result, NSInteger status){
                }];
    }
}

- (void)loadAvatar:(void (^)(NSData *))completion {
    NSString *path = self.user[@"avatarUrl"];
    if (![path isKindOfClass:NSString.class] || ![path hasPrefix:@"/api/users/"])
        return;
    NSUInteger generation = self.generation;
    NSURL *url = [NSURL URLWithString:path relativeToURL:self.origin];
    [[self.session dataTaskWithURL:url
                 completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                     if (!error && generation == self.generation && [path isEqual:self.user[@"avatarUrl"]] &&
                         [(NSHTTPURLResponse *)response statusCode] == 200 && data.length <= 450 * 1024)
                         completion(data);
                 }] resume];
}

- (void)saveNickname:(NSString *)nickname
              avatar:(NSData *)jpeg
        changeAvatar:(BOOL)change
          completion:(SCAccountCompletion)completion {
    SCAccountCompletion savePhoto = ^(NSDictionary *profile, NSString *error) {
        if (error || ![profile[@"user"] isKindOfClass:NSDictionary.class]) {
            completion(nil, error ?: @"Invalid profile response.");
            return;
        }
        self.user = profile[@"user"];
        if (!change) {
            completion(profile, nil);
            return;
        }
        NSDictionary *payload =
            jpeg ? @{@"mimeType" : @"image/jpeg", @"imageBase64" : [jpeg base64EncodedStringWithOptions:0]} : nil;
        [self authorizedRequest:@"api/users/me/avatar"
                         method:jpeg ? @"POST" : @"DELETE"
                           body:payload
                     completion:^(NSDictionary *result, NSString *uploadError) {
                         if (uploadError) {
                             completion(profile, @"Name saved. Could not update your photo. Please retry.");
                             return;
                         }
                         if (jpeg && [result[@"user"] isKindOfClass:NSDictionary.class])
                             self.user = result[@"user"];
                         else {
                             NSMutableDictionary *user = self.user.mutableCopy;
                             [user removeObjectForKey:@"avatarUrl"];
                             self.user = user;
                         }
                         completion(@{@"user" : self.user}, nil);
                     }];
    };
    if ([nickname isEqual:self.user[@"nickname"]])
        savePhoto(@{@"user" : self.user}, nil);
    else
        [self authorizedRequest:@"api/users/me" method:@"PATCH" body:@{@"nickname" : nickname} completion:savePhoto];
}

#pragma mark - Delegate

- (void)URLSession:(NSURLSession *)session
                          task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response
                    newRequest:(NSURLRequest *)request
             completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil);
}

#pragma mark - Private Methods

- (void)authenticate:(NSString *)action body:(NSDictionary *)body completion:(SCAccountCompletion)completion {
    NSUInteger generation = ++self.generation;
    [self request:[@"api/auth/" stringByAppendingString:action]
           method:@"POST"
             body:body
           bearer:nil
            reply:^(NSDictionary *result, NSInteger status) {
                if (generation != self.generation)
                    return;
                NSString *error = [self messageForStatus:status];
                if (!error &&
                    (![result[@"user"] isKindOfClass:NSDictionary.class] ||
                     ![result[@"user"][@"username"] isKindOfClass:NSString.class] || ![self acceptTokens:result])) {
                    error = @"Unable to save your session. Please log in again.";
                }
                if (!error)
                    self.user = result[@"user"];
                completion(result, error);
            }];
}

- (void)authorizedRequest:(NSString *)path
                   method:(NSString *)method
                     body:(NSDictionary *)body
               completion:(SCAccountCompletion)completion {
    NSUInteger generation = self.generation;
    NSString *token = self.accessToken;
    SCServerReply finish = ^(NSDictionary *result, NSInteger status) {
        if (generation != self.generation)
            return;
        if (status == 401)
            [self clearSession];
        NSString *error = [self messageForStatus:status];
        if ([path hasPrefix:@"v1/"]) {
            if (status == 409)
                error = @"The playlist changed. Refresh it and try again.";
            if (status == 400)
                error = @"Check the library item and try again.";
            if (status == 403 || status == 404)
                error = @"This playlist is no longer available to you.";
        }
        if ([path hasPrefix:@"api/rooms"] || [path hasPrefix:@"api/social"] || [path hasPrefix:@"api/dm"]) {
            if (status == 400)
                error = @"Check your input and try again.";
            if (status == 403)
                error = @"You no longer have access to this action.";
            if (status == 404)
                error = @"This person or room is unavailable.";
            if (status == 409)
                error = @"The state changed. Refresh and try again.";
        }
        completion(result, error);
    };
    SCServerReply retry = ^(NSDictionary *result, NSInteger status) {
        if (generation != self.generation)
            return;
        if (status != 200) {
            finish(nil, status);
            return;
        }
        [self request:path method:method body:body bearer:self.accessToken reply:finish];
    };
    if (!token.length) {
        [self refresh:retry];
        return;
    }
    [self request:path
           method:method
             body:body
           bearer:token
            reply:^(NSDictionary *result, NSInteger status) {
                if (generation != self.generation)
                    return;
                if (status != 401)
                    finish(result, status);
                else if (![token isEqual:self.accessToken])
                    retry(nil, 200);
                else
                    [self refresh:retry];
            }];
}

- (void)refresh:(SCServerReply)reply {
    if (!self.hasSession) {
        reply(nil, 401);
        return;
    }
    [self.refreshWaiters addObject:[reply copy]];
    if (self.refreshWaiters.count > 1)
        return;
    NSUInteger generation = self.generation;
    [self request:@"api/auth/refresh"
           method:@"POST"
             body:@{@"refreshToken" : self.refreshToken}
           bearer:nil
            reply:^(NSDictionary *result, NSInteger status) {
                if (generation != self.generation)
                    return;
                if (status == 200 && ![self acceptTokens:result])
                    status = 401;
                NSArray *waiters = self.refreshWaiters.copy;
                [self.refreshWaiters removeAllObjects];
                for (SCServerReply waiter in waiters)
                    waiter(nil, status);
            }];
}

- (BOOL)acceptTokens:(NSDictionary *)result {
    NSString *access = result[@"accessToken"];
    NSString *refresh = result[@"refreshToken"];
    if (![access isKindOfClass:NSString.class] || !access.length || ![refresh isKindOfClass:NSString.class] ||
        !refresh.length)
        return NO;
    NSMutableDictionary *query = self.tokenQuery;
    NSDictionary *values = @{
        (__bridge id)kSecValueData : [refresh dataUsingEncoding:NSUTF8StringEncoding],
        (__bridge id)kSecAttrAccessible : (__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    };
    OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)values);
    if (status == errSecItemNotFound) {
        [query addEntriesFromDictionary:values];
        status = SecItemAdd((__bridge CFDictionaryRef)query, NULL);
    }
    if (status != errSecSuccess)
        return NO;
    BOOL renewing = self.refreshToken.length && self.user;
    self.accessToken = access;
    self.refreshToken = refresh;
    if (renewing)
        [NSNotificationCenter.defaultCenter postNotificationName:SCAccessRenewed object:self];
    return YES;
}

- (void)clearSession {
    self.generation++;
    [self.refreshWaiters removeAllObjects];
    self.user = nil;
    self.accessToken = nil;
    self.refreshToken = nil;
    if (self.origin)
        SecItemDelete((__bridge CFDictionaryRef)self.tokenQuery);
    [NSNotificationCenter.defaultCenter postNotificationName:SCSessionEnded object:self];
}

- (void)request:(NSString *)path
         method:(NSString *)method
           body:(NSDictionary *)body
         bearer:(NSString *)token
          reply:(SCServerReply)reply {
    if (!self.origin) {
        reply(nil, -1);
        return;
    }
    NSArray *parts = [path componentsSeparatedByString:@"?"];
    NSURLComponents *url =
        [NSURLComponents componentsWithURL:[self.origin URLByAppendingPathComponent:parts.firstObject]
                   resolvingAgainstBaseURL:YES];
    if (parts.count == 2)
        url.percentEncodedQuery = parts.lastObject;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url.URL];
    BOOL library = [path hasPrefix:@"v1/"];
    request.HTTPMethod = method;
    if (body) {
        request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    if (token)
        [request setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    [[self.session dataTaskWithRequest:request
                     completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                         NSInteger status = [(NSHTTPURLResponse *)response statusCode];
                         id result =
                             data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
                         if (error)
                             status = 0;
                         if (![result isKindOfClass:NSDictionary.class])
                             result = nil;
                         if (status >= 200 && status < 300) {
                             if (![result[@"code"] isEqual:library ? @0 : @200])
                                 status = 502;
                             else if (library) {
                                 result = result[@"data"];
                                 if (![result isKindOfClass:NSDictionary.class])
                                     status = 502;
                             }
                         }
                         reply(result, status);
                     }] resume];
}

- (NSString *)messageForStatus:(NSInteger)status {
    switch (status) {
        case 200:
        case 201:
            return nil;
        case -1:
            return @"Configure SpotifyServer before signing in.";
        case 0:
            return @"Cannot reach SpotifyServer. Check your connection and retry.";
        case 400:
            return @"Check your account details and try again.";
        case 401:
            return @"Check your username or email and password.";
        case 409:
            return @"That username or email is already in use.";
        case 429:
            return @"Too many attempts. Please wait a minute.";
        default:
            return @"SpotifyServer is unavailable. Try again later.";
    }
}

#pragma mark - Getters

- (BOOL)hasSession {
    return self.refreshToken.length > 0;
}

- (NSMutableDictionary *)tokenQuery {
    return [@{
        (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService : @"SCAccountClient.refresh",
        (__bridge id)kSecAttrAccount : self.origin.absoluteString
    } mutableCopy];
}

@end
