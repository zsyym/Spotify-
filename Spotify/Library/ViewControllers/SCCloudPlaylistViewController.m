#import "SCCollaborationViewController.h"
#import "SCRealtimeClient.h"
#import "SCCloudPlaylistViewController.h"
#import "SCLibrarySync.h"
#import "SCPlaybackManager.h"

@interface SCCloudPlaylistViewController ()
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSDictionary *playlist;
@property (nonatomic, copy) NSArray<SCTrack *> *tracks;
@property (nonatomic, assign) BOOL busy;
@property (nonatomic, assign) BOOL reloadPending;
@end

@implementation SCCloudPlaylistViewController

#pragma mark - Lifecycle

- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.identifier = identifier;
        self.title = title;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(receive:) name:SCRealtimeEvent object:nil];
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
    [self reload];
}

#pragma mark - Actions

- (void)receive:(NSNotification *)note {
    if (self.navigationController.topViewController != self)
        return;
    NSString *event = note.userInfo[@"event"];
    if ([event isEqual:@"auth.ok"] ||
        ([event isEqual:@"playlist.changed"] && [self.identifier isEqual:note.userInfo[@"data"][@"playlistId"]])) {
        if (self.busy)
            self.reloadPending = YES;
        else
            [self reload];
    }
}

- (void)reload {
    if (self.busy)
        return;
    self.reloadPending = NO;
    self.busy = YES;
    [SCLibrarySync.shared loadPlaylist:self.identifier
                            completion:^(NSDictionary *result, NSString *error) {
                                self.busy = NO;
                                [self.refreshControl endRefreshing];
                                if (self.reloadPending) {
                                    [self reload];
                                    return;
                                }
                                self.playlist = result[@"playlist"];
                                self.tracks = result[@"tracks"];
                                self.title = self.playlist[@"title"] ?: self.title;
                                self.navigationItem.rightBarButtonItems = nil;
                                if ([self.playlist[@"user_id"] isEqual:SCAccountClient.shared.user[@"id"]]) {
                                    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
                                        initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
                                                style:UIBarButtonItemStylePlain
                                               target:self
                                               action:@selector(editPlaylist)];
                                    self.navigationItem.rightBarButtonItems = @[
                                        self.navigationItem.rightBarButtonItem,
                                        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"person.2"]
                                                                         style:UIBarButtonItemStylePlain
                                                                        target:self
                                                                        action:@selector(members)]
                                    ];
                                }
                                [self.tableView reloadData];
                                if (error)
                                    [self showError:error];
                            }];
}

- (void)members {
    SCCollaborationViewController *page = [SCCollaborationViewController new];
    page.playlistID = self.identifier;
    [self.navigationController pushViewController:page animated:YES];
}

- (void)editPlaylist {
    if (self.busy)
        return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Edit playlist"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = self.title;
    }];
    UITextField *name = alert.textFields.firstObject;
    [alert
        addAction:[UIAlertAction
                      actionWithTitle:@"Rename"
                                style:UIAlertActionStyleDefault
                              handler:^(UIAlertAction *action) {
                                  NSString *title = [name.text
                                      stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                                  if (title.length)
                                      [self write:@{@"action" : @"edit", @"title" : title}];
                              }]];
    [alert addAction:[UIAlertAction
                         actionWithTitle:@"Delete playlist…"
                                   style:UIAlertActionStyleDestructive
                                 handler:^(UIAlertAction *action) {
                                     UIAlertController *confirm =
                                         [UIAlertController alertControllerWithTitle:@"Delete this playlist?"
                                                                             message:self.title
                                                                      preferredStyle:UIAlertControllerStyleAlert];
                                     [confirm addAction:[UIAlertAction actionWithTitle:@"Delete"
                                                                                 style:UIAlertActionStyleDestructive
                                                                               handler:^(UIAlertAction *a) {
                                                                                   [self
                                                                                       write:@{@"action" : @"delete"}];
                                                                               }]];
                                     [confirm addAction:[UIAlertAction actionWithTitle:@"Cancel"
                                                                                 style:UIAlertActionStyleCancel
                                                                               handler:nil]];
                                     [self presentViewController:confirm animated:YES completion:nil];
                                 }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Delegate / DataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.tracks.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (!self.playlist)
        return self.busy ? @"Loading…" : @"Pull to refresh";
    return self.tracks.count ? [NSString stringWithFormat:@"%lu tracks", (unsigned long)self.tracks.count]
                             : @"Use a song’s menu to add tracks";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"track"];
    if (!cell)
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"track"];
    SCTrack *track = self.tracks[indexPath.row];
    cell.textLabel.text = track.title;
    cell.detailTextLabel.text = track.subtitle;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [SCPlaybackManager.sharedManager playQueue:self.tracks
                                       atIndex:indexPath.row
                                        source:self.title
                                    identifier:[@"server:" stringByAppendingString:self.identifier]];
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return [self.playlist[@"role"] isEqual:@"editor"] ||
           [self.playlist[@"user_id"] isEqual:SCAccountClient.shared.user[@"id"]];
}

- (void)tableView:(UITableView *)tableView
    commitEditingStyle:(UITableViewCellEditingStyle)style
     forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (style != UITableViewCellEditingStyleDelete || self.busy)
        return;
    NSString *resource = [@"netease:" stringByAppendingString:self.tracks[indexPath.row].identifier];
    [self write:@{@"action" : @"remove", @"tracks" : @[ resource ]}];
}

#pragma mark - Private Methods

- (void)write:(NSDictionary *)fields {
    if (self.busy || !self.playlist)
        return;
    self.busy = YES;
    NSMutableDictionary *op = fields.mutableCopy;
    op[@"playlist_id"] = self.identifier;
    op[@"version"] = self.playlist[@"version"];
    [SCLibrarySync.shared writePlaylist:op
                             completion:^(NSDictionary *result, NSString *error) {
                                 self.busy = NO;
                                 if (error)
                                     [self showError:error];
                                 if (!error && [fields[@"action"] isEqual:@"delete"])
                                     [self.navigationController popViewControllerAnimated:YES];
                                 else
                                     [self reload];
                             }];
}

- (void)showError:(NSString *)message {
    if (!self.view.window || self.presentedViewController)
        return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Playlist"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
