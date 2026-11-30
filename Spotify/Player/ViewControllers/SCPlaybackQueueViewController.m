#import "SCPlaybackQueueViewController.h"
#import "SCMusicStyle.h"
#import "SCPlaybackManager.h"
#import "SCPlaybackQueueCell.h"
#import "SCPlaybackQueueView.h"

@interface SCPlaybackQueueViewController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) SCPlaybackQueueView *queueView;
@property (nonatomic, strong) SCPlaybackSnapshot *state;

@end

@implementation SCPlaybackQueueViewController

#pragma mark - Lifecycle

- (void)loadView {
    self.queueView = [SCPlaybackQueueView new];
    self.view = self.queueView;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.state = SCPlaybackManager.sharedManager.snapshot;
    [self.queueView.tableView registerClass:SCPlaybackQueueCell.class forCellReuseIdentifier:@"track"];
    self.queueView.tableView.dataSource = self;
    self.queueView.tableView.delegate = self;
    [self.queueView.closeButton addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(playbackChanged:)
                                                 name:SCPlaybackDidChangeNotification
                                               object:SCPlaybackManager.sharedManager];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Actions

- (void)close {
    [self dismissViewControllerAnimated:![SCAnimation reduceMotionEnabled] completion:nil];
}

- (void)playbackChanged:(NSNotification *)notification {
    SCPlaybackSnapshot *next = SCPlaybackManager.sharedManager.snapshot;
    BOOL changed = next.queue != self.state.queue || next.index != self.state.index || next.mode != self.state.mode;
    self.state = next;
    if (changed) {
        [self.queueView.tableView reloadData];
    }
}

- (void)showTrackInfo:(SCPlaybackTrack *)track {
    if (self.presentedViewController) {
        return;
    }
    UIAlertController *info = [UIAlertController alertControllerWithTitle:track.title
                                                                  message:track.artistName ?: track.subtitle
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [info addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:info animated:![SCAnimation reduceMotionEnabled] completion:nil];
}

#pragma mark - Delegate / DataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"NOW PLAYING" : @"NEXT UP";
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    UITableViewHeaderFooterView *header = (UITableViewHeaderFooterView *)view;
    UIBackgroundConfiguration *background = [UIBackgroundConfiguration clearConfiguration];
    background.backgroundColor = SCColor.background;
    header.backgroundConfiguration = background;
    UIListContentConfiguration *content = [UIListContentConfiguration plainHeaderConfiguration];
    content.text = section == 0 ? @"NOW PLAYING" : @"NEXT UP";
    content.textProperties.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    content.textProperties.color = SCColor.textTertiary;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(10, SCSpacingLG, 6, SCSpacingLG);
    header.contentConfiguration = content;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!self.state.track) {
        return 0;
    }
    if (section == 0) {
        return 1;
    }
    if (self.state.mode == SCPlaybackModeRepeatAll) {
        return self.state.queue.count - 1;
    }
    return self.state.queue.count - self.state.index - 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    SCPlaybackQueueCell *cell = [tableView dequeueReusableCellWithIdentifier:@"track" forIndexPath:path];
    [cell configureWithTrack:self.state.queue[[self queueIndexForPath:path]] current:path.section == 0];
    __weak typeof(self) weakSelf = self;
    cell.moreAction = ^(SCPlaybackTrack *track) {
        [weakSelf showTrackInfo:track];
    };
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:![SCAnimation reduceMotionEnabled]];
    if (path.section == 1) {
        [SCAnimation impactLight];
        [SCPlaybackManager.sharedManager selectQueueIndex:[self queueIndexForPath:path]];
    }
}

#pragma mark - Private Methods

- (NSUInteger)queueIndexForPath:(NSIndexPath *)path {
    if (path.section == 0) {
        return self.state.index;
    }
    return (self.state.index + 1 + path.row) % self.state.queue.count;
}

@end
