#import "SCLibraryStore.h"
#import "SCRoomViewController.h"
#import "SCPlaybackManager.h"

@interface SCRoomViewController ()
@property (nonatomic, copy) NSArray *messages;
@property (nonatomic, assign) NSUInteger revision;
@end

@implementation SCRoomViewController

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:SCRoomChanged object:nil];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Leave"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(leave)];
}

#pragma mark - Public Methods

- (void)reload {
    [SCListeningSession.shared refresh];
    [self render];
    [self fetchChat];
}

- (void)event:(NSString *)event data:(NSDictionary *)data {
    if ([event isEqual:@"auth.ok"] ||
        ([event isEqual:@"room.chat"] && [data[@"roomId"] isEqual:SCListeningSession.shared.room[@"id"]]))
        [self fetchChat];
}

#pragma mark - Actions

- (void)leave {
    [self send:@"leave" body:nil];
}

- (void)changed:(NSNotification *)notification {
    if (!SCListeningSession.shared.room) {
        if (self.navigationController.topViewController == self)
            [self.navigationController popViewControllerAnimated:YES];
        return;
    }
    [self render];
}

- (void)chooseSong {
    NSMutableArray *tracks = [NSMutableArray new];
    NSDictionary *current = SCListeningSession.shared.currentTrack;
    if (current)
        [tracks addObject:current];
    for (SCTrack *track in [SCLibraryStore.sharedStore recentItemsForKind:@"track"]) {
        if ([track.identifier isEqual:current[@"id"]])
            continue;
        [tracks addObject:@{
            @"id" : track.identifier,
            @"name" : track.title,
            @"artistNames" : track.subtitle ?: @"",
            @"duration" : @(track.duration)
        }];
        if (tracks.count >= 15)
            break;
    }
    UIAlertController *menu = [UIAlertController
        alertControllerWithTitle:@"Add to queue"
                         message:tracks.count ? @"Now playing and recent songs" : @"Play a song first."
                  preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSDictionary *track in tracks)
        [menu addAction:[UIAlertAction actionWithTitle:track[@"name"]
                                                 style:UIAlertActionStyleDefault
                                               handler:^(UIAlertAction *action) {
                                                   [self send:@"queue" body:@{@"track" : track}];
                                               }]];
    [self presentMenu:menu];
}

- (void)selectEntry:(NSDictionary *)entry {
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:entry[@"track"][@"name"]
                                                                  message:nil
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    if (self.canControl)
        [menu addAction:[UIAlertAction actionWithTitle:@"Play for everyone"
                                                 style:UIAlertActionStyleDefault
                                               handler:^(UIAlertAction *action) {
                                                   [self send:@"playback"
                                                         body:@{@"action" : @"switch", @"track" : entry[@"track"]}];
                                               }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"Remove from queue"
                                             style:UIAlertActionStyleDestructive
                                           handler:^(UIAlertAction *action) {
                                               [self send:[@"queue/" stringByAppendingString:entry[@"id"]] body:nil];
                                           }]];
    [self presentMenu:menu];
}

- (void)seek {
    [self ask:@"Seek for everyone"
        placeholder:@"Position in seconds"
             submit:^(NSString *text) {
                 double seconds = 0;
                 NSScanner *scanner = [NSScanner scannerWithString:text];
                 if (![scanner scanDouble:&seconds] || !scanner.isAtEnd || !isfinite(seconds) || seconds < 0 ||
                     seconds > 86400) {
                     [self showError:@"Enter a valid number of seconds."];
                     return;
                 }
                 [self send:@"playback" body:@{@"action" : @"seek", @"positionMs" : @((long long)(seconds * 1000))}];
             }];
}

- (void)compose {
    [self ask:@"Room chat"
        placeholder:@"Write a message"
             submit:^(NSString *text) {
                 [self send:@"messages"
                       body:@{@"clientMsgId" : NSUUID.UUID.UUIDString, @"type" : @"text", @"body" : text}];
             }];
}

#pragma mark - Private Methods

- (void)send:(NSString *)action body:(NSDictionary *)body {
    [SCListeningSession.shared change:action
                                 body:body
                           completion:^(NSDictionary *result, NSString *error) {
                               if (error)
                                   [self showError:error];
                               else if ([action isEqual:@"messages"])
                                   [self fetchChat];
                           }];
}

- (void)fetchChat {
    NSString *identifier = SCListeningSession.shared.room[@"id"];
    if (!identifier)
        return;
    NSUInteger revision = ++self.revision;
    NSString *path = [NSString stringWithFormat:@"api/rooms/%@/messages", identifier];
    [SCAccountClient.shared
        authorizedRequest:path
                   method:@"GET"
                     body:nil
               completion:^(NSDictionary *result, NSString *error) {
                   if (revision != self.revision || ![identifier isEqual:SCListeningSession.shared.room[@"id"]])
                       return;
                   if (error)
                       [self showError:error];
                   else {
                       self.messages = result[@"messages"];
                       [self render];
                   }
               }];
}

- (void)render {
    NSDictionary *room = SCListeningSession.shared.room;
    if (!room)
        return;
    self.title = room[@"name"];
    __weak typeof(self) weakSelf = self;
    NSMutableArray *controls = [NSMutableArray new];
    NSString *code = [NSString stringWithFormat:@"Invite code  %@", room[@"inviteCode"]];
    NSString *info = [NSString
        stringWithFormat:@"%lu listening · Invite friends from Messages", (unsigned long)[room[@"members"] count]];
    [controls addObject:[SCSocialRow title:code detail:info symbol:@"person.2" action:nil]];
    NSDictionary *track = room[@"currentTrack"];
    if ([track isKindOfClass:NSDictionary.class]) {
        BOOL playing = [room[@"isPlaying"] boolValue];
        [controls addObject:[SCSocialRow title:track[@"name"]
                                        detail:playing ? @"Playing · Tap to resync" : @"Paused"
                                        symbol:@"music.note"
                                        action:^{
                                            [SCListeningSession.shared syncPlayer];
                                        }]];
        if (self.canControl) {
            [controls addObject:[SCSocialRow title:playing ? @"Pause for everyone" : @"Play for everyone"
                                            detail:nil
                                            symbol:playing ? @"pause.fill" : @"play.fill"
                                            action:^{
                                                [weakSelf send:@"playback"
                                                          body:@{@"action" : playing ? @"pause" : @"play"}];
                                            }]];
            [controls addObject:[SCSocialRow title:@"Seek"
                                            detail:nil
                                            symbol:@"forward"
                                            action:^{
                                                [weakSelf seek];
                                            }]];
        }
    }
    NSMutableArray *queue = [NSMutableArray new];
    [queue addObject:[SCSocialRow title:@"Add a song"
                                 detail:@"Select a queued song to play it"
                                 symbol:@"plus"
                                 action:^{
                                     [weakSelf chooseSong];
                                 }]];
    if ([room[@"queue"] isKindOfClass:NSArray.class])
        for (NSDictionary *entry in room[@"queue"]) {
            [queue addObject:[SCSocialRow title:entry[@"track"][@"name"]
                                         detail:entry[@"track"][@"artistNames"]
                                         symbol:@"music.note"
                                         action:^{
                                             [weakSelf selectEntry:entry];
                                         }]];
        }
    NSMutableArray *chat = [NSMutableArray new];
    [chat addObject:[SCSocialRow title:@"Write a message"
                                detail:nil
                                symbol:@"square.and.pencil"
                                action:^{
                                    [weakSelf compose];
                                }]];
    for (NSDictionary *message in self.messages.reverseObjectEnumerator) {
        NSString *author = [message[@"senderId"] isEqual:SCAccountClient.shared.user[@"id"]]
                               ? @"You"
                               : [@"Member " stringByAppendingString:message[@"senderId"]];
        [chat addObject:[SCSocialRow title:message[@"body"] detail:author symbol:nil action:nil]];
    }
    [self display:@[ controls, queue, chat ] headers:@[ @"Listen together", @"Queue", @"Room chat" ]];
}

#pragma mark - Getters

- (BOOL)canControl {
    NSDictionary *room = SCListeningSession.shared.room;
    return [room[@"controlMode"] isEqual:@"everyone"] || [room[@"hostId"] isEqual:SCAccountClient.shared.user[@"id"]];
}
@end
