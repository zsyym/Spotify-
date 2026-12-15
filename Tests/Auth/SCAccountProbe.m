#import "SCRealtimeProbe.h"
#import <UIKit/UIKit.h>
#import "SCAccountClient.h"
#import "SCRegistrationFormModel.h"
#import "SCLibraryStore.h"
#import "SCLibrarySync.h"

@interface SCAccountProbe : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation SCAccountProbe
#pragma mark - Private Methods

- (void)mark:(NSString *)result {
    [result writeToFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/check"]
             atomically:YES
               encoding:NSUTF8StringEncoding
                  error:nil];
}

- (void)testLibrary {
    SCAccountClient *client = SCAccountClient.shared;
    [client saveNickname:@"Sync probe"
                  avatar:nil
            changeAvatar:NO
              completion:^(NSDictionary *result, NSString *error) {
                  if (error || ![client.user[@"nickname"] isEqual:@"Sync probe"]) {
                      [self mark:@"profile"];
                      return;
                  }
                  SCLibraryStore *store = SCLibraryStore.sharedStore;
                  SCTrack *track = [SCTrack new];
                  track.identifier = @"347230";
                  track.title = @"Test";
                  NSString *key =
                      [NSString stringWithFormat:@"SCLibrary.v3.%@.%@",
                                                 [NSBundle.mainBundle objectForInfoDictionaryKey:@"SCServerBaseURL"],
                                                 client.user[@"id"]];
                  [store selectAccount:key];
                  [store setSaved:YES item:track];
                  [store beginListeningToTrack:track];
                  [store accumulateListeningTime:12];
                  [store accumulateListeningTime:-9];
                  [store finishListening];
                  [store finishListening];
                  NSArray *batch = store.pendingOperations;
                  [store selectAccount:@"other-account"];
                  if ([store containsItem:track] || store.pendingOperations.count ||
                      [store recentItemsForKind:@"track"].count) {
                      [self mark:@"isolation"];
                      return;
                  }
                  [store selectAccount:key];
                  if (![batch isEqual:store.pendingOperations] || batch.count != 2) {
                      [self mark:@"offline"];
                      return;
                  }
                  // Simulate a lost response after the server committed the original batch.
                  [client authorizedRequest:@"v1/me/sync"
                                     method:@"POST"
                                       body:@{@"operations" : batch}
                                 completion:^(NSDictionary *reply, NSString *failure) {
                                     if (failure) {
                                         [self mark:failure];
                                         return;
                                     }
                                     [SCLibrarySync.shared start];
                                     [self waitForSync:60];
                                 }];
              }];
}

- (void)waitForSync:(NSInteger)remaining {
    SCLibraryStore *store = SCLibraryStore.sharedStore;
    if (store.pendingOperations.count || [store.cursor isEqual:@"0"]) {
        if (!remaining) {
            [self mark:@"queue timeout"];
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10), dispatch_get_main_queue(), ^{
            [self waitForSync:remaining - 1];
        });
        return;
    }
    [SCAccountClient.shared
        authorizedRequest:@"v1/me/sync"
                   method:@"GET"
                     body:nil
               completion:^(NSDictionary *result, NSString *error) {
                   NSArray *changes = result[@"changes"];
                   [store selectAccount:@"new-device"];
                   [store applyChanges:changes cursor:result[@"cursor"] ?: @"0"];
                   if (error || changes.count != 2 || ![store containsKind:@"track" identifier:@"347230"] ||
                       [store recentItemsForKind:@"track"].count != 1) {
                       [self mark:@"replay"];
                       return;
                   }
                   [SCAccountClient.shared authorizedRequest:@"v1/me/report?period=day"
                                                      method:@"GET"
                                                        body:nil
                                                  completion:^(NSDictionary *report, NSString *failure) {
                                                      if (failure || ![report[@"plays"] isEqual:@1] ||
                                                          ![report[@"listened_ms"] isEqual:@12000]) {
                                                          [self mark:@"report"];
                                                          return;
                                                      }
                                                      [self testPlaylist];
                                                  }];
               }];
}

- (void)testPlaylist {
    SCLibrarySync *sync = SCLibrarySync.shared;
    [sync writePlaylist:@{@"action" : @"create", @"title" : @"Probe playlist"}
             completion:^(NSDictionary *result, NSString *error) {
                 NSDictionary *op = [result[@"changes"] firstObject][@"operation"];
                 if (error || !op[@"playlist_id"]) {
                     [self mark:@"create"];
                     return;
                 }
                 NSDictionary *add = @{
                     @"action" : @"add",
                     @"playlist_id" : op[@"playlist_id"],
                     @"version" : op[@"version"],
                     @"tracks" : @[ @"netease:347230" ]
                 };
                 [sync writePlaylist:add
                          completion:^(NSDictionary *added, NSString *addError) {
                              if (addError) {
                                  [self mark:@"add"];
                                  return;
                              }
                              [sync writePlaylist:add
                                       completion:^(NSDictionary *conflict, NSString *conflictError) {
                                           if (!conflictError) {
                                               [self mark:@"conflict"];
                                               return;
                                           }
                                           [sync loadPlaylist:op[@"playlist_id"]
                                                   completion:^(NSDictionary *detail, NSString *detailError) {
                                                       SCTrack *track = [detail[@"tracks"] firstObject];
                                                       if (detailError || ![track.identifier isEqual:@"347230"]) {
                                                           [self mark:@"detail"];
                                                           return;
                                                       }
                                                       [self finishPlaylist:detail[@"playlist"]
                                                                    actions:@[ @"edit", @"remove", @"delete" ]];
                                                   }];
                                       }];
                          }];
             }];
}

- (void)finishPlaylist:(NSDictionary *)playlist actions:(NSArray *)actions {
    if (!actions.count) {
        [self testPhoto];
        return;
    }
    NSString *action = actions.firstObject;
    NSMutableDictionary *op =
        [@{@"action" : action, @"playlist_id" : playlist[@"id"], @"version" : playlist[@"version"]} mutableCopy];
    if ([action isEqual:@"edit"])
        op[@"title"] = @"Renamed";
    if ([action isEqual:@"remove"])
        op[@"tracks"] = @[ @"netease:347230" ];
    [SCLibrarySync.shared writePlaylist:op
                             completion:^(NSDictionary *result, NSString *error) {
                                 NSDictionary *change = [result[@"changes"] firstObject][@"operation"];
                                 if (error || !change[@"version"]) {
                                     [self mark:action];
                                     return;
                                 }
                                 [self finishPlaylist:@{@"id" : playlist[@"id"], @"version" : change[@"version"]}
                                              actions:[actions subarrayWithRange:NSMakeRange(1, actions.count - 1)]];
                             }];
}

- (void)testPhoto {
    SCAccountClient *client = SCAccountClient.shared;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8, 8)];
    NSData *jpeg = [renderer JPEGDataWithCompressionQuality:0.8
                                                    actions:^(UIGraphicsImageRendererContext *context) {
                                                        [UIColor.greenColor setFill];
                                                        [context fillRect:context.format.bounds];
                                                    }];
    [client saveNickname:@"Sync probe"
                  avatar:jpeg
            changeAvatar:YES
              completion:^(NSDictionary *result, NSString *error) {
                  if (error) {
                      [self mark:@"photo upload"];
                      return;
                  }
                  [client loadAvatar:^(NSData *data) {
                      if (![jpeg isEqual:data]) {
                          [self mark:@"photo download"];
                          return;
                      }
                      [client saveNickname:@"Sync probe"
                                    avatar:nil
                              changeAvatar:YES
                                completion:^(NSDictionary *deleted, NSString *deleteError) {
                                    if (deleteError || client.user[@"avatarUrl"]) {
                                        [self mark:@"photo deletion"];
                                        return;
                                    }
                                    [SCLibrarySync.shared stop];
                                    [client logout];
                                    [self mark:client.hasSession ? @"failed" : @"restore"];
                                }];
                  }];
              }];
}

#pragma mark - Delegate

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [UIWindow new];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    SCAccountClient *client = SCAccountClient.shared;
    NSString *step = NSProcessInfo.processInfo.environment[@"STEP"];
    NSString *name = NSProcessInfo.processInfo.environment[@"ACCOUNT"];
    NSString *password = NSProcessInfo.processInfo.environment[@"PASSWORD"];
    if ([step isEqual:@"register"]) {
        SCRegistrationFormModel *model = [SCRegistrationFormModel new];
        model.username = name;
        model.password = password;
        model.email = @"";
        if (model.validationMessage) {
            [self mark:@"invalid"];
            return YES;
        }
        [client registerUsername:name
                           email:@""
                        password:password
                      completion:^(NSDictionary *result, NSString *error) {
                          if (error || !client.hasSession || ![result[@"recoveryCode"] length]) {
                              [self mark:@"registration failed"];
                              return;
                          }
                          [client
                              securityAction:@"change-password"
                                        body:@{@"oldPassword" : @"wrong", @"newPassword" : password}
                                  completion:^(NSDictionary *response, NSString *denied) {
                                      if (!denied || !client.hasSession) {
                                          [self mark:@"session lost"];
                                          return;
                                      }
                                      [client
                                          securityAction:@"security-question"
                                                    body:@{
                                                        @"password" : password,
                                                        @"securityQuestion" : @"Probe?",
                                                        @"securityAnswer" : NSUUID.UUID.UUIDString
                                                    }
                                              completion:^(NSDictionary *saved, NSString *failure) {
                                                  if (failure) {
                                                      [self mark:@"question"];
                                                      return;
                                                  }
                                                  [client
                                                      securityAction:@"recovery-options"
                                                                body:@{@"account" : name}
                                                          completion:^(NSDictionary *options, NSString *problem) {
                                                              [self mark:!problem &&
                                                                                 [options[@"hasSecurityQuestion"]
                                                                                     boolValue] &&
                                                                                 [options[@"hasRecoveryCode"] boolValue]
                                                                             ? @"register"
                                                                             : @"options"];
                                                          }];
                                              }];
                                  }];
                      }];
    } else if ([step isEqual:@"restore"]) {
        if (!client.hasSession) {
            [self mark:@"missing"];
            return YES;
        }
        __block int remaining = 2;
        for (int i = 0; i < 2; i++)
            [client restore:^(NSDictionary *result, NSString *error) {
                if (error || ![client.user[@"username"] isEqual:name]) {
                    [self mark:error ?: @"wrong user"];
                    return;
                }
                if (--remaining == 0) {
                    [self testLibrary];
                }
            }];
    } else {
        if (client.hasSession) {
            [self mark:@"retained"];
            return YES;
        }
        [client login:name
              password:@"incorrect"
            completion:^(NSDictionary *result, NSString *error) {
                if (!error || client.hasSession) {
                    [self mark:@"wrong pass accepted"];
                    return;
                }
                [client login:name
                      password:password
                    completion:^(NSDictionary *result, NSString *error) {
                        if (error || !client.hasSession) {
                            [self mark:error ?: @"failed"];
                            return;
                        }
                        [[SCRealtimeProbe new] runWithCompletion:^(NSString *result) {
                            [self mark:result];
                        }];
                    }];
            }];
    }
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(SCAccountProbe.class));
    }
}
