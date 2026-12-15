#import "SCSidebarViewController.h"
#import "SCMusicStyle.h"
#import "SCSidebarItemCell.h"

@interface SCSidebarViewController ()

@property (nonatomic, copy) NSArray<NSString *> *titles;
@property (nonatomic, copy) NSArray<NSString *> *symbols;

@end

@implementation SCSidebarViewController

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.titles = @[
        @"Guest",
        @"Add account",
        @"Listening history",
        @"What’s new",
        @"Settings and privacy",
        @"Friends & listening",
        @"Playlist invitations",
        @"Listening report"
    ];
    self.symbols = @[
        @"person.crop.circle.fill",
        @"person.badge.plus",
        @"clock",
        @"bell",
        @"gearshape",
        @"person.2.fill",
        @"envelope",
        @"chart.bar"
    ];
    self.tableView.backgroundColor = [SCColor.surface colorWithAlphaComponent:0.94];
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark];
    self.tableView.backgroundView = [[UIVisualEffectView alloc] initWithEffect:blur];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
    self.tableView.separatorColor = SCColor.hairline;
    self.tableView.separatorInset = UIEdgeInsetsMake(0, SCSpacingLG, 0, SCSpacingLG);
    self.tableView.accessibilityViewIsModal = YES;
    [self.tableView registerClass:SCSidebarItemCell.class forCellReuseIdentifier:@"row"];
}

#pragma mark - Delegate / DataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.titles.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)path {
    return path.row == SCSidebarProfile ? 96 : 56;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    SCSidebarItemCell *cell = [tableView dequeueReusableCellWithIdentifier:@"row" forIndexPath:path];
    [cell showTitle:self.titles[path.row] symbol:self.symbols[path.row] profile:path.row == SCSidebarProfile];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (self.selection) {
        self.selection(path.row, self.titles[path.row]);
    }
}

@end
