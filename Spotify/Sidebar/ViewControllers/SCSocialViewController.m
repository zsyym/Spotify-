#import "SCSocialViewController.h"
#import "SCConversationViewController.h"
#import "SCRoomViewController.h"

@interface SCSocialViewController ()
@property (nonatomic, copy) NSArray *people;
@property (nonatomic, copy) NSArray *chats;
@property (nonatomic, copy) NSDictionary *profile;
@property (nonatomic, copy) NSString *list;
@property (nonatomic, copy) NSString *query;
@property (nonatomic, copy) NSString *failure;
@property (nonatomic, assign) NSUInteger revision;
@property (nonatomic, assign) BOOL scheduled;
@property (nonatomic, strong) NSTimer *refreshTimer;
@end

@implementation SCSocialViewController

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Friends & listening";
    self.list = @"friends";
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSearch
                                                      target:self
                                                      action:@selector(search)];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    __weak typeof(self) weakSelf = self;
    self.refreshTimer = [NSTimer scheduledTimerWithTimeInterval:60
                                                        repeats:YES
                                                          block:^(NSTimer *timer) {
                                                              [weakSelf reload];
                                                          }];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self.refreshTimer invalidate];
    self.refreshTimer = nil;
}

#pragma mark - Public Methods

- (void)reload {
    if (!SCAccountClient.shared.user) {
        [self display:@[ @[ [SCSocialRow title:@"Log in to connect with friends"
                                        detail:nil
                                        symbol:@"person"
                                        action:nil] ] ]
              headers:@[ @"" ]];
        return;
    }
    NSUInteger revision = ++self.revision;
    self.failure = nil;
    NSString *path = [@"api/social/" stringByAppendingString:self.list];
    if (self.query) {
        NSString *encoded =
            [self.query stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
        path = [@"api/users/search?q=" stringByAppendingString:encoded];
    }
    [SCAccountClient.shared authorizedRequest:path
                                       method:@"GET"
                                         body:nil
                                   completion:^(NSDictionary *result, NSString *error) {
                                       if (revision != self.revision)
                                           return;
                                       self.people = result[@"friends"] ?: result[@"users"] ?: @[];
                                       if (error)
                                           self.failure = error;
                                       [self render];
                                   }];
    [SCAccountClient.shared authorizedRequest:@"api/dm/conversations"
                                       method:@"GET"
                                         body:nil
                                   completion:^(NSDictionary *result, NSString *error) {
                                       if (revision != self.revision)
                                           return;
                                       self.chats = result[@"conversations"] ?: @[];
                                       if (error)
                                           self.failure = error;
                                       [self render];
                                   }];
    [SCAccountClient.shared authorizedRequest:@"api/users/me"
                                       method:@"GET"
                                         body:nil
                                   completion:^(NSDictionary *result, NSString *error) {
                                       if (revision != self.revision)
                                           return;
                                       self.profile = result[@"user"];
                                       if (error)
                                           self.failure = error;
                                       [self render];
                                   }];
}

- (void)event:(NSString *)event data:(NSDictionary *)data {
    if ([event isEqual:@"disconnected"]) {
        [self render];
        return;
    }
    if (![event isEqual:@"auth.ok"] && ![event hasPrefix:@"social."] && ![event hasPrefix:@"dm."] &&
        ![event isEqual:@"presence.update"] && ![event isEqual:@"nowplaying.update"] && ![event hasPrefix:@"room."])
        return;
    if (self.scheduled)
        return;
    self.scheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        self.scheduled = NO;
        if (self.view.window)
            [self reload];
    });
}

#pragma mark - Actions

- (void)search {
    [self ask:@"Find people"
        placeholder:@"Username or nickname"
             submit:^(NSString *text) {
                 self.query = text;
                 self.people = @[];
                 [self reload];
             }];
}

- (void)chooseList {
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:@"People"
                                                                  message:nil
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *key in @[ @"friends", @"following", @"followers", @"blocks" ]) {
        [menu addAction:[UIAlertAction actionWithTitle:key.capitalizedString
                                                 style:UIAlertActionStyleDefault
                                               handler:^(UIAlertAction *action) {
                                                   self.query = nil;
                                                   self.list = key;
                                                   self.people = @[];
                                                   [self reload];
                                               }]];
    }
    [self presentMenu:menu];
}

- (void)person:(NSDictionary *)person {
    NSString *identifier = person[@"id"];
    BOOL blocked = !self.query && [self.list isEqual:@"blocks"];
    BOOL following = [person[@"isFollowing"] boolValue];
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:person[@"nickname"]
                                                                  message:person[@"bio"]
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    if (!blocked) {
        if ([person[@"isFriend"] boolValue]) {
            [menu addAction:[UIAlertAction actionWithTitle:@"Message"
                                                     style:UIAlertActionStyleDefault
                                                   handler:^(UIAlertAction *action) {
                                                       [SCAccountClient.shared
                                                           authorizedRequest:@"api/dm/conversations"
                                                                      method:@"POST"
                                                                        body:@{@"peerId" : identifier}
                                                                  completion:^(NSDictionary *result, NSString *error) {
                                                                      if (error)
                                                                          [self showError:error];
                                                                      else
                                                                          [self openChat:result[@"conversation"]];
                                                                  }];
                                                   }]];
        }
        [menu addAction:[UIAlertAction actionWithTitle:following ? @"Unfollow" : @"Follow"
                                                 style:UIAlertActionStyleDefault
                                               handler:^(UIAlertAction *action) {
                                                   [self
                                                       update:[@"api/social/follow/" stringByAppendingString:identifier]
                                                       method:following ? @"DELETE" : @"POST"
                                                         body:nil];
                                               }]];
    }
    [menu addAction:[UIAlertAction actionWithTitle:blocked ? @"Unblock" : @"Block"
                                             style:blocked ? UIAlertActionStyleDefault : UIAlertActionStyleDestructive
                                           handler:^(UIAlertAction *action) {
                                               [self update:[@"api/social/block/" stringByAppendingString:identifier]
                                                     method:blocked ? @"DELETE" : @"POST"
                                                       body:nil];
                                           }]];
    [self presentMenu:menu];
}

- (void)privacy {
    BOOL hidden = [self.profile[@"statusHidden"] boolValue];
    BOOL sharing = SCListeningSession.shared.sharing;
    UIAlertController *menu = [UIAlertController
        alertControllerWithTitle:@"Status & privacy"
                         message:@"Listening activity is shared only with mutual friends when enabled for this session."
                  preferredStyle:UIAlertControllerStyleActionSheet];
    [menu addAction:[UIAlertAction actionWithTitle:@"Set status for one hour"
                                             style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *action) {
                                               [self ask:@"Set status"
                                                   placeholder:@"What’s happening?"
                                                        submit:^(NSString *text) {
                                                            [self update:@"api/status"
                                                                  method:@"PUT"
                                                                    body:@{@"text" : text, @"clearAfter" : @"1h"}];
                                                        }];
                                           }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"Clear status"
                                             style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *action) {
                                               [self update:@"api/status" method:@"DELETE" body:nil];
                                           }]];
    [menu addAction:[UIAlertAction
                        actionWithTitle:hidden ? @"Show status" : @"Hide status"
                                  style:UIAlertActionStyleDefault
                                handler:^(UIAlertAction *action) {
                                    [self update:@"api/status/visibility" method:@"PUT" body:@{@"hidden" : @(!hidden)}];
                                }]];
    [menu addAction:[UIAlertAction actionWithTitle:sharing ? @"Stop sharing playback" : @"Share playback with friends"
                                             style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *action) {
                                               [SCListeningSession.shared
                                                   setSharingEnabled:!sharing
                                                          completion:^(NSDictionary *result, NSString *error) {
                                                              if (error)
                                                                  [self showError:error];
                                                              [self reload];
                                                          }];
                                           }]];
    [self presentMenu:menu];
}

- (void)openRoom {
    if (SCListeningSession.shared.room) {
        [self.navigationController pushViewController:[SCRoomViewController new] animated:YES];
        return;
    }
    UIAlertController *menu =
        [UIAlertController alertControllerWithTitle:@"Listen together"
                                            message:@"Joining synchronizes your player with the room."
                                     preferredStyle:UIAlertControllerStyleActionSheet];
    [menu addAction:[UIAlertAction actionWithTitle:@"Create a friends-only room"
                                             style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *action) {
                                               [self ask:@"Room name"
                                                   placeholder:@"Listening party"
                                                        submit:^(NSString *text) {
                                                            [self join:@{
                                                                @"name" : text,
                                                                @"privacy" : @"friends",
                                                                @"controlMode" : @"everyone"
                                                            }
                                                                create:YES];
                                                        }];
                                           }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"Enter invite code"
                                             style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *action) {
                                               [self ask:@"Join room"
                                                   placeholder:@"Invite code"
                                                        submit:^(NSString *text) {
                                                            [self join:@{@"inviteCode" : text} create:NO];
                                                        }];
                                           }]];
    NSString *roomID = self.profile[@"activeRoomId"];
    if ([roomID isKindOfClass:NSString.class]) {
        [menu addAction:[UIAlertAction actionWithTitle:@"Return to my room"
                                                 style:UIAlertActionStyleDefault
                                               handler:^(UIAlertAction *action) {
                                                   [self join:@{@"roomId" : roomID} create:NO];
                                               }]];
    }
    [self presentMenu:menu];
}

#pragma mark - Private Methods

- (void)openChat:(NSDictionary *)chat {
    if (!chat[@"id"] || self.navigationController.topViewController != self)
        return;
    [self.navigationController pushViewController:[[SCConversationViewController alloc] initWithConversation:chat]
                                         animated:YES];
}

- (void)update:(NSString *)path method:(NSString *)method body:(NSDictionary *)body {
    [SCAccountClient.shared authorizedRequest:path
                                       method:method
                                         body:body
                                   completion:^(NSDictionary *result, NSString *error) {
                                       if (error)
                                           [self showError:error];
                                       [self reload];
                                   }];
}

- (void)render {
    __weak typeof(self) weakSelf = self;
    NSString *room = SCListeningSession.shared.room[@"name"];
    NSDictionary *status = self.profile[@"status"];
    NSString *text = [status isKindOfClass:NSDictionary.class] ? status[@"text"] : nil;
    NSArray *actions = @[
        [SCSocialRow title:@"Listen together"
                    detail:room ?: @"Create or join a room"
                    symbol:@"headphones"
                    action:^{
                        [weakSelf openRoom];
                    }],
        [SCSocialRow title:@"Status & privacy"
                    detail:text
                               ?: (SCListeningSession.shared.sharing ? @"Sharing with friends"
                                                                     : @"Playback sharing off")symbol:@"lock"
                    action:^{
                        [weakSelf privacy];
                    }],
        [SCSocialRow title:@"Browse people"
                    detail:@"Friends, following, followers and blocks"
                    symbol:@"person.2"
                    action:^{
                        [weakSelf chooseList];
                    }]
    ];
    NSMutableArray *chats = [NSMutableArray new];
    for (NSDictionary *chat in self.chats) {
        NSString *name = chat[@"peer"][@"nickname"];
        NSInteger count = [chat[@"unreadCount"] integerValue];
        NSString *detail = count ? [NSString stringWithFormat:@"%ld unread", (long)count] : @"Open conversation";
        [chats addObject:[SCSocialRow title:name
                                     detail:detail
                                     symbol:count ? @"message.fill" : @"message"
                                     action:^{
                                         [weakSelf openChat:chat];
                                     }]];
    }
    NSMutableArray *users = [NSMutableArray new];
    for (NSDictionary *user in self.people) {
        if ([user[@"isSelf"] boolValue])
            continue;
        NSString *detail = [@"@" stringByAppendingString:user[@"username"] ?: @""];
        NSDictionary *presence = user[@"status"];
        NSDictionary *playing = user[@"nowPlaying"];
        if ([presence isKindOfClass:NSDictionary.class] && [presence[@"text"] length])
            detail = [detail stringByAppendingFormat:@" · %@", presence[@"text"]];
        if ([playing isKindOfClass:NSDictionary.class] && [playing[@"track"] isKindOfClass:NSDictionary.class])
            detail = [detail stringByAppendingFormat:@" · ♫ %@", playing[@"track"][@"name"]];
        if ([user[@"isFriend"] boolValue])
            detail = [detail stringByAppendingString:@" · Friends"];
        else if ([user[@"isFollowing"] boolValue])
            detail = [detail stringByAppendingString:@" · Following"];
        [users addObject:[SCSocialRow title:user[@"nickname"]
                                     detail:detail
                                     symbol:[user[@"online"] boolValue] ? @"circle.fill" : @"circle"
                                     action:^{
                                         [weakSelf person:user];
                                     }]];
    }
    if (!users.count)
        [users addObject:[SCSocialRow title:@"Find people"
                                     detail:@"Follow each other to start chatting."
                                     symbol:@"magnifyingglass"
                                     action:^{
                                         [weakSelf search];
                                     }]];
    NSString *header = self.failure ?: (SCRealtimeClient.shared.connected ? @"Connected" : @"Connecting…");
    [self display:@[ actions, chats, users ]
          headers:@[ header, chats.count ? @"Messages" : @"", self.query ?: self.list.capitalizedString ]];
}
@end
