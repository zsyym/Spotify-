#import "SCPlaybackQueueViewController.h"
#import "SCMusicStyle.h"
#import "SCPlaybackManager.h"
#import "SCPlaybackQueueCell.h"
#import "SCPlaybackQueueView.h"

@interface SCPlaybackQueueViewController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) SCPlaybackManager *playbackManager;
@property (nonatomic, strong) SCPlaybackQueueView *queueView;
@property (nonatomic, strong) SCPlaybackQueueSnapshot *state;
@property (nonatomic) BOOL applyingMove;
@property (nonatomic, copy) NSArray<SCPlaybackQueueItem *> *displayedPriorityItems, *displayedUpcomingItems;

@end

@implementation SCPlaybackQueueViewController

#pragma mark - Lifecycle

- (instancetype)init {
    return [self initWithPlaybackManager:SCPlaybackManager.sharedManager];
}

- (instancetype)initWithPlaybackManager:(SCPlaybackManager *)playbackManager {
    if ((self = [super initWithNibName:nil bundle:nil]))
        _playbackManager = playbackManager;
    return self;
}

- (void)loadView {
    self.queueView = [SCPlaybackQueueView new];
    self.view = self.queueView;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.state = self.playbackManager.queueSnapshot;
    [self updateDisplayItems];
    self.queueView.tableView.editing = YES;
    self.queueView.tableView.allowsSelectionDuringEditing = YES;
    [self.queueView.clearButton addTarget:self
                                   action:@selector(clearUpcoming)
                         forControlEvents:UIControlEventTouchUpInside];
    [self updateEmptyState];
    [self.queueView.tableView registerClass:SCPlaybackQueueCell.class forCellReuseIdentifier:@"track"];
    self.queueView.tableView.dataSource = self;
    self.queueView.tableView.delegate = self;
    [self.queueView.closeButton addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(playbackChanged:)
                                                 name:SCPlaybackDidChangeNotification
                                               object:self.playbackManager];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Actions

- (void)close {
    [self dismissViewControllerAnimated:![SCAnimation reduceMotionEnabled] completion:nil];
}

- (void)playbackChanged:(NSNotification *)notification {
    SCPlaybackQueueSnapshot *next = self.playbackManager.queueSnapshot;
    self.queueView.modeLabel.text =
        [NSString stringWithFormat:@"%@ · %@",
                                   next.shuffleEnabled ? @"随机" : @"顺序",
                                   @[ @"不循环", @"列表循环", @"单曲循环" ][next.repeatMode]];
    SCPlaybackQueueCell *current = [self.queueView.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0
                                                                                                      inSection:0]];
    [current renderPlaybackState:self.playbackManager.snapshot];
    if (next == self.state)
        return;
    NSArray *oldIDs = [self.state.upcomingItems valueForKey:@"queueItemID"];
    NSArray *newIDs = [next.upcomingItems valueForKey:@"queueItemID"];
    NSUInteger oldPriorityCount = [self itemsForSection:1].count;
    BOOL sameCurrent = [self.state.currentItem.queueItemID isEqual:next.currentItem.queueItemID];
    self.state = next;
    [self updateDisplayItems];
    [self updateEmptyState];
    if (self.applyingMove || ([oldIDs isEqual:newIDs] && sameCurrent))
        return;
    if (sameCurrent && oldIDs.count == newIDs.count + 1) {
        NSMutableArray *removed = oldIDs.mutableCopy;
        for (NSString *identifier in newIDs)
            [removed removeObject:identifier];
        if (removed.count == 1) {
            NSString *identifier = removed.firstObject;
            NSUInteger oldRow = [oldIDs indexOfObject:identifier];
            NSUInteger expectedPriority = oldPriorityCount - (oldRow < oldPriorityCount ? 1 : 0);
            if ([self itemsForSection:1].count != expectedPriority) {
                [self.queueView.tableView reloadData];
                return;
            }
            NSIndexPath *path = oldRow < oldPriorityCount ? [NSIndexPath indexPathForRow:oldRow inSection:1]
                                                          : [NSIndexPath indexPathForRow:oldRow - oldPriorityCount
                                                                               inSection:2];
            [self.queueView.tableView deleteRowsAtIndexPaths:@[ path ]
                                            withRowAnimation:UITableViewRowAnimationAutomatic];
            return;
        }
    }
    [self.queueView.tableView reloadData];
}

- (void)clearUpcoming {
    [self.playbackManager clearUpcomingQueue];
}

- (void)updateEmptyState {
    self.queueView.modeLabel.text =
        [NSString stringWithFormat:@"%@ · %@",
                                   self.state.shuffleEnabled ? @"随机" : @"顺序",
                                   @[ @"不循环", @"列表循环", @"单曲循环" ][self.state.repeatMode]];
    self.queueView.emptyLabel.hidden = self.state.currentItem != nil;
    self.queueView.clearButton.enabled = self.state.upcomingItems.count > 0;
}

- (void)showTrackInfo:(SCPlaybackTrack *)track {
    if (self.presentedViewController) {
        return;
    }
    UIAlertController *info = [UIAlertController alertControllerWithTitle:track.title
                                                                  message:track.artistName ?: track.subtitle
                                                           preferredStyle:UIAlertControllerStyleAlert];
    SCTrack *value = [SCTrack new];
    value.identifier = track.identifier;
    value.title = track.title;
    value.subtitle = track.subtitle;
    value.artworkName = track.artworkName;
    value.artworkURL = track.artworkURL;
    value.albumIdentifier = track.albumIdentifier;
    if (track.artistName || track.artistIdentifier) {
        SCArtist *artist = [SCArtist new];
        artist.name = track.artistName ?: @"";
        artist.identifier = track.artistIdentifier ?: @"";
        value.artist = artist;
    }
    [info addAction:[UIAlertAction actionWithTitle:@"Play next"
                                             style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *action) {
                                               [self.playbackManager addTrack:value playNext:YES];
                                           }]];
    [info addAction:[UIAlertAction actionWithTitle:@"Add to queue"
                                             style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *action) {
                                               [self.playbackManager addTrack:value playNext:NO];
                                           }]];
    [info addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:info animated:![SCAnimation reduceMotionEnabled] completion:nil];
}

#pragma mark - Delegate / DataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 3;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[ @"NOW PLAYING", @"PLAY NEXT", @"NEXT UP" ][section];
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    UITableViewHeaderFooterView *header = (UITableViewHeaderFooterView *)view;
    UIBackgroundConfiguration *background = [UIBackgroundConfiguration clearConfiguration];
    background.backgroundColor = SCColor.background;
    header.backgroundConfiguration = background;
    UIListContentConfiguration *content = [UIListContentConfiguration plainHeaderConfiguration];
    content.text = @[ @"NOW PLAYING", @"PLAY NEXT", @"NEXT UP" ][section];
    content.textProperties.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    content.textProperties.color = SCColor.textTertiary;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(10, SCSpacingLG, 6, SCSpacingLG);
    header.contentConfiguration = content;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!self.state.currentItem)
        return 0;
    if (section == 0)
        return 1;
    return [self itemsForSection:section].count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    SCPlaybackQueueCell *cell = [tableView dequeueReusableCellWithIdentifier:@"track" forIndexPath:path];
    [cell configureWithTrack:[self itemForPath:path].track current:path.section == 0];
    if (path.section == 0)
        [cell renderPlaybackState:self.playbackManager.snapshot];
    __weak typeof(self) weakSelf = self;
    cell.moreAction = ^(SCPlaybackTrack *track) {
        [weakSelf showTrackInfo:track];
    };
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:![SCAnimation reduceMotionEnabled]];
    if (path.section > 0) {
        [SCAnimation impactLight];
        [self.playbackManager selectQueueItemID:[self itemForPath:path].queueItemID];
    }
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)path {
    return path.section > 0;
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)path {
    return path.section > 0 && self.state.historyForwardCount == 0;
}

- (void)tableView:(UITableView *)tableView
    commitEditingStyle:(UITableViewCellEditingStyle)style
     forRowAtIndexPath:(NSIndexPath *)path {
    if (style == UITableViewCellEditingStyleDelete)
        [self.playbackManager removeQueueItemID:[self itemForPath:path].queueItemID];
}

- (NSIndexPath *)tableView:(UITableView *)tableView
    targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)source
                         toProposedIndexPath:(NSIndexPath *)target {
    return source.section == target.section ? target : source;
}

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)source toIndexPath:(NSIndexPath *)target {
    if (self.state.version != self.playbackManager.queueSnapshot.version) {
        self.state = self.playbackManager.queueSnapshot;
        [self updateDisplayItems];
        [tableView reloadData];
        return;
    }
    self.applyingMove = YES;
    NSArray *items = [self itemsForSection:source.section];
    if (source.row == target.row) {
        self.applyingMove = NO;
        return;
    }
    SCPlaybackQueueItem *item = items[source.row];
    NSUInteger before = target.row > source.row ? target.row + 1 : target.row;
    NSString *targetID = before < items.count ? [items[before] queueItemID] : nil;
    [self.playbackManager moveQueueItemID:item.queueItemID beforeItemID:targetID];
    self.applyingMove = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.queueView.tableView reloadData];
    });
}

#pragma mark - Private Methods

- (void)updateDisplayItems {
    NSArray<SCPlaybackQueueItem *> *items = self.state.upcomingItems;
    NSUInteger priorityCount = 0;
    while (priorityCount < items.count && items[priorityCount].priority)
        priorityCount++;
    self.displayedPriorityItems = [items subarrayWithRange:NSMakeRange(0, priorityCount)];
    self.displayedUpcomingItems = [items subarrayWithRange:NSMakeRange(priorityCount, items.count - priorityCount)];
}

- (NSArray<SCPlaybackQueueItem *> *)itemsForSection:(NSInteger)section {
    return section == 1 ? self.displayedPriorityItems : self.displayedUpcomingItems;
}

- (SCPlaybackQueueItem *)itemForPath:(NSIndexPath *)path {
    return path.section == 0 ? self.state.currentItem : [self itemsForSection:path.section][path.row];
}
@end
