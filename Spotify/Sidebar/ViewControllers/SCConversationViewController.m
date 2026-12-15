#import "SCConversationViewController.h"
#import "SCPlaybackManager.h"

@interface SCConversationViewController ()
@property (nonatomic, copy) NSDictionary *conversation;
@property (nonatomic, copy) NSArray<NSDictionary *> *messages;
@property (nonatomic, copy) NSDictionary *failedMessage;
@property (nonatomic, copy) NSString *peerRead;
@property (nonatomic, copy) NSString *marked;
@property (nonatomic, assign) BOOL older;
@property (nonatomic, assign) BOOL fetching;
@property (nonatomic, assign) BOOL again;
@property (nonatomic, assign) BOOL sending;
@end

@implementation SCConversationViewController

#pragma mark - Lifecycle

- (instancetype)initWithConversation:(NSDictionary *)conversation {
    if ((self = [super init])) {
        _conversation = conversation;
        _peerRead = conversation[@"peerLastReadMessageId"] ?: @"0";
        _messages = @[];
        self.title = conversation[@"peer"][@"nickname"];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCompose
                                                      target:self
                                                      action:@selector(compose)],
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
                                                      target:self
                                                      action:@selector(share)]
    ];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self markRead];
}

#pragma mark - Public Methods

- (void)reload {
    [self fetchEarlier:NO];
    [SCAccountClient.shared authorizedRequest:@"api/dm/conversations"
                                       method:@"GET"
                                         body:nil
                                   completion:^(NSDictionary *result, NSString *error) {
                                       for (NSDictionary *chat in result[@"conversations"]) {
                                           if ([chat[@"id"] isEqual:self.conversation[@"id"]])
                                               [self updateReceipt:chat[@"peerLastReadMessageId"]];
                                       }
                                   }];
}

- (void)event:(NSString *)event data:(NSDictionary *)data {
    if ([event isEqual:@"auth.ok"] || [event isEqual:@"social.unfollow"] || [event isEqual:@"presence.update"])
        [self reload];
    if (![data[@"conversationId"] isEqual:self.conversation[@"id"]])
        return;
    if ([event isEqual:@"dm.message"])
        [self fetchEarlier:NO];
    if ([event isEqual:@"dm.read"] && [data[@"userId"] isEqual:self.conversation[@"peer"][@"id"]])
        [self updateReceipt:data[@"lastReadMessageId"]];
}

#pragma mark - Actions

- (void)compose {
    if (self.sending)
        return;
    [self ask:@"New message"
        placeholder:@"Write a message"
             submit:^(NSString *text) {
                 [self send:@{@"clientMsgId" : NSUUID.UUID.UUIDString, @"type" : @"text", @"body" : text}];
             }];
}

- (void)share {
    if (self.sending)
        return;
    NSDictionary *track = SCListeningSession.shared.currentTrack;
    NSDictionary *room = SCListeningSession.shared.room;
    UIAlertController *menu =
        [UIAlertController alertControllerWithTitle:@"Share"
                                            message:(!track && !room) ? @"Play a song or join a room first." : nil
                                     preferredStyle:UIAlertControllerStyleActionSheet];
    if (track)
        [menu addAction:[UIAlertAction actionWithTitle:track[@"name"]
                                                 style:UIAlertActionStyleDefault
                                               handler:^(UIAlertAction *action) {
                                                   [self send:@{
                                                       @"clientMsgId" : NSUUID.UUID.UUIDString,
                                                       @"type" : @"track",
                                                       @"payload" : track
                                                   }];
                                               }]];
    if (room)
        [menu addAction:[UIAlertAction actionWithTitle:@"Invite to listening room"
                                                 style:UIAlertActionStyleDefault
                                               handler:^(UIAlertAction *action) {
                                                   [self send:@{
                                                       @"clientMsgId" : NSUUID.UUID.UUIDString,
                                                       @"type" : @"room_invite",
                                                       @"payload" : @{@"roomId" : room[@"id"]}
                                                   }];
                                               }]];
    [self presentMenu:menu];
}

#pragma mark - Delegate / DataSource

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    [self markRead];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (!decelerate)
        [self markRead];
}

#pragma mark - Private Methods

- (void)send:(NSDictionary *)message {
    if (self.sending)
        return;
    self.sending = YES;
    [SCAccountClient.shared authorizedRequest:[self.path stringByAppendingString:@"/messages"]
                                       method:@"POST"
                                         body:message
                                   completion:^(NSDictionary *result, NSString *error) {
                                       self.sending = NO;
                                       self.failedMessage = error ? message : nil;
                                       if (error) {
                                           [self render];
                                           [self showError:error];
                                       } else
                                           [self fetchEarlier:NO];
                                   }];
}

- (void)fetchEarlier:(BOOL)earlier {
    if (self.fetching) {
        self.again = YES;
        return;
    }
    self.fetching = YES;
    NSString *anchor = (earlier ? self.messages.firstObject : self.messages.lastObject)[@"id"];
    NSString *suffix = anchor ? [NSString stringWithFormat:@"?%@Id=%@", earlier ? @"before" : @"after", anchor] : @"";
    NSString *path = [NSString stringWithFormat:@"%@/messages%@", self.path, suffix];
    [SCAccountClient.shared
        authorizedRequest:path
                   method:@"GET"
                     body:nil
               completion:^(NSDictionary *result, NSString *error) {
                   self.fetching = NO;
                   if (error) {
                       if ([result[@"code"] integerValue] == 403 || [result[@"code"] integerValue] == 404) {
                           self.messages = @[];
                           self.older = NO;
                           self.failedMessage = nil;
                           [self render];
                       }
                       [self showError:error];
                       return;
                   }
                   NSArray *page = result[@"messages"];
                   BOOL more = [result[@"hasMore"] boolValue];
                   if (!anchor || earlier)
                       self.older = more;
                   NSMutableDictionary *unique = [NSMutableDictionary new];
                   for (NSDictionary *row in [self.messages arrayByAddingObjectsFromArray:page])
                       unique[row[@"id"]] = row;
                   self.messages = [unique.allValues
                       sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
                           return [a[@"id"] compare:b[@"id"] options:NSNumericSearch];
                       }];
                   [self render];
                   if (!earlier && page.count) {
                       [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:self.messages.count - 1
                                                                                 inSection:1]
                                             atScrollPosition:UITableViewScrollPositionBottom
                                                     animated:NO];
                   }
                   if (self.again || (!earlier && anchor && more && page.count)) {
                       self.again = NO;
                       [self fetchEarlier:NO];
                   } else
                       [self markRead];
               }];
}

- (void)markRead {
    if (!self.view.window || self.navigationController.topViewController != self ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive)
        return;
    NSString *last = self.messages.lastObject[@"id"];
    NSIndexPath *newest = self.messages.count ? [NSIndexPath indexPathForRow:self.messages.count - 1 inSection:1] : nil;
    if (!newest || ![self.tableView.indexPathsForVisibleRows containsObject:newest] || self.presentedViewController)
        return;
    if (!last || [last isEqual:self.marked])
        return;
    self.marked = last;
    [SCAccountClient.shared authorizedRequest:[self.path stringByAppendingString:@"/read"]
                                       method:@"POST"
                                         body:@{@"lastReadMessageId" : last}
                                   completion:^(NSDictionary *result, NSString *error) {
                                       if (error && [last isEqual:self.marked])
                                           self.marked = nil;
                                   }];
}

- (void)updateReceipt:(NSString *)identifier {
    if (identifier && [identifier compare:self.peerRead options:NSNumericSearch] == NSOrderedDescending) {
        self.peerRead = identifier;
        [self render];
    }
}

- (void)render {
    __weak typeof(self) weakSelf = self;
    NSMutableArray *actions = [NSMutableArray new];
    if (self.failedMessage)
        [actions addObject:[SCSocialRow title:@"Retry failed message"
                                       detail:nil
                                       symbol:@"arrow.clockwise"
                                       action:^{
                                           [weakSelf send:weakSelf.failedMessage];
                                       }]];
    if (self.older)
        [actions addObject:[SCSocialRow title:@"Earlier messages"
                                       detail:nil
                                       symbol:@"clock"
                                       action:^{
                                           [weakSelf fetchEarlier:YES];
                                       }]];
    NSMutableArray *rows = [NSMutableArray new];
    for (NSDictionary *message in self.messages) {
        BOOL mine = [message[@"senderId"] isEqual:SCAccountClient.shared.user[@"id"]];
        BOOL seen = [message[@"id"] compare:self.peerRead options:NSNumericSearch] != NSOrderedDescending;
        NSString *detail = mine ? (seen ? @"You · Read" : @"You · Sent") : self.title;
        NSString *text = message[@"body"];
        NSString *symbol = nil;
        dispatch_block_t action = nil;
        NSDictionary *payload = message[@"payload"];
        if ([message[@"type"] isEqual:@"track"]) {
            text = payload[@"name"];
            symbol = @"music.note";
            action = ^{
                SCTrack *track = [SCListeningSession trackFromPayload:payload];
                if (!track || SCListeningSession.shared.room) {
                    [weakSelf showError:@"Check this track or leave the listening room first."];
                    return;
                }
                [SCPlaybackManager.sharedManager playQueue:@[ track ] atIndex:0 source:@"Messages"];
            };
        } else if ([message[@"type"] isEqual:@"room_invite"]) {
            text = [@"Join " stringByAppendingString:payload[@"roomName"]];
            symbol = @"headphones";
            action = ^{
                [weakSelf join:@{@"inviteCode" : payload[@"inviteCode"]} create:NO];
            };
        }
        [rows addObject:[SCSocialRow title:text detail:detail symbol:symbol action:action]];
    }
    [self display:@[ actions, rows ] headers:@[ @"", rows.count ? @"" : @"Tap Compose to start chatting" ]];
}

#pragma mark - Getters

- (NSString *)path {
    return [@"api/dm/conversations/" stringByAppendingString:self.conversation[@"id"]];
}
@end
