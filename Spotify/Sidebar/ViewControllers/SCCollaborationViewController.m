#import "SCCollaborationViewController.h"
#import "SCLibrarySync.h"

@interface SCCollaborationViewController ()
@property (nonatomic, assign) NSUInteger revision;
@property (nonatomic, assign) BOOL saving;
@end

@implementation SCCollaborationViewController

#pragma mark - Public Methods

- (void)event:(NSString *)event data:(NSDictionary *)data {
    [super event:event data:data];
    if ([event isEqual:@"playlist.changed"] && (!self.playlistID || [self.playlistID isEqual:data[@"playlistId"]]))
        [self reload];
}

- (void)reload {
    self.title = self.playlistID ? @"Playlist members" : @"Playlist invitations";
    NSUInteger revision = ++self.revision;
    if (!SCAccountClient.shared.hasSession) {
        [self display:@[ @[] ] headers:@[ @"Sign in to collaborate" ]];
        return;
    }
    NSString *path = self.playlistID ? [NSString stringWithFormat:@"v1/playlists/%@?limit=1", self.playlistID]
                                     : @"v1/me/invitations";
    [SCAccountClient.shared authorizedRequest:path
                                       method:@"GET"
                                         body:nil
                                   completion:^(NSDictionary *result, NSString *error) {
                                       if (revision != self.revision)
                                           return;
                                       if (error) {
                                           [self display:@[ @[] ] headers:@[ error ]];
                                           return;
                                       }
                                       if (!self.playlistID) {
                                           [self showInvitations:result[@"items"]];
                                           return;
                                       }
                                       NSDictionary *playlist = result[@"playlist"];
                                       if (![playlist[@"role"] isEqual:@"owner"]) {
                                           [self display:@[ @[] ] headers:@[ @"Only the owner can manage members." ]];
                                           return;
                                       }
                                       [SCAccountClient.shared
                                           authorizedRequest:@"api/social/friends"
                                                      method:@"GET"
                                                        body:nil
                                                  completion:^(NSDictionary *people, NSString *failure) {
                                                      if (revision != self.revision)
                                                          return;
                                                      [self showMembers:playlist friends:people[@"friends"]];
                                                      if (failure)
                                                          [self showError:failure];
                                                  }];
                                   }];
}

#pragma mark - Private Methods

- (void)showInvitations:(NSArray *)items {
    __weak typeof(self) weakSelf = self;
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *item in [items isKindOfClass:NSArray.class] ? items : @[]) {
        [rows addObject:[SCSocialRow title:item[@"title"]
                                    detail:[@"Accept as " stringByAppendingString:item[@"role"]]
                                    symbol:@"envelope"
                                    action:^{
                                        [weakSelf write:@{
                                            @"action" : @"accept",
                                            @"playlist_id" : item[@"playlist_id"],
                                            @"version" : item[@"version"]
                                        }];
                                    }]];
    }
    [self display:@[ rows ] headers:@[ rows.count ? @"Tap to accept" : @"No pending invitations" ]];
}

- (void)showMembers:(NSDictionary *)playlist friends:(NSArray *)friends {
    NSMutableArray *members = [NSMutableArray array], *available = [NSMutableArray array];
    NSMutableSet *ids = [NSMutableSet set];
    __weak typeof(self) weakSelf = self;
    for (NSDictionary *person in playlist[@"members"]) {
        [ids addObject:person[@"user_id"]];
        NSString *detail =
            [person[@"role"] stringByAppendingString:[person[@"accepted"] boolValue] ? @"" : @" · pending"];
        [members addObject:[SCSocialRow title:person[@"nickname"]
                                       detail:detail
                                       symbol:@"person"
                                       action:^{
                                           [weakSelf manage:person version:playlist[@"version"]];
                                       }]];
    }
    for (NSDictionary *person in [friends isKindOfClass:NSArray.class] ? friends : @[]) {
        if ([ids containsObject:person[@"id"]])
            continue;
        [available addObject:[SCSocialRow title:person[@"nickname"]
                                         detail:person[@"username"]
                                         symbol:@"person.badge.plus"
                                         action:^{
                                             [weakSelf manage:person version:playlist[@"version"]];
                                         }]];
    }
    [self display:@[ members, available ]
          headers:@[
              members.count ? @"Members" : @"No members yet",
              available.count ? @"Invite a mutual friend" : @"No more friends to invite"
          ]];
}

- (void)manage:(NSDictionary *)person version:(NSNumber *)version {
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:person[@"nickname"]
                                                                  message:nil
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *role in @[ @"reader", @"editor", @"revoke" ]) {
        BOOL remove = [role isEqual:@"revoke"];
        if ((remove && !person[@"user_id"]) || [role isEqual:person[@"role"]])
            continue;
        NSString *title = remove                     ? @"Revoke access"
                          : [role isEqual:@"editor"] ? @"Allow editing"
                                                     : @"Allow listening only";
        [menu
            addAction:[UIAlertAction actionWithTitle:title
                                               style:remove ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault
                                             handler:^(UIAlertAction *action) {
                                                 NSMutableDictionary *op = [@{
                                                     @"action" : remove ? @"revoke" : @"invite",
                                                     @"playlist_id" : self.playlistID,
                                                     @"member_id" : person[@"user_id"] ?: person[@"id"],
                                                     @"version" : version
                                                 } mutableCopy];
                                                 if (!remove)
                                                     op[@"role"] = role;
                                                 [self write:op];
                                             }]];
    }
    [self presentMenu:menu];
}

- (void)write:(NSDictionary *)operation {
    if (self.saving)
        return;
    self.saving = YES;
    [SCLibrarySync.shared writePlaylist:operation
                             completion:^(NSDictionary *result, NSString *error) {
                                 self.saving = NO;
                                 [self reload];
                                 if (error)
                                     [self showError:error];
                             }];
}
@end
