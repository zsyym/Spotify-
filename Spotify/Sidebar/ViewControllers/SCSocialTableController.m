#import "SCSocialTableController.h"
#import "SCRoomViewController.h"

@interface SCSocialRow ()
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *detail;
@property (nonatomic, copy) NSString *symbol;
@property (nonatomic, copy) dispatch_block_t action;
@end

@implementation SCSocialRow

#pragma mark - Public Methods

+ (instancetype)title:(NSString *)title
               detail:(NSString *)detail
               symbol:(NSString *)symbol
               action:(dispatch_block_t)action {
    SCSocialRow *row = [self new];
    row.title = title;
    row.detail = detail;
    row.symbol = symbol;
    row.action = action;
    return row;
}
@end

@interface SCSocialTableController ()
@property (nonatomic, copy) NSArray<NSArray<SCSocialRow *> *> *rows;
@property (nonatomic, copy) NSArray<NSString *> *headers;
@end

@implementation SCSocialTableController

#pragma mark - Lifecycle

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(receive:) name:SCRealtimeEvent object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
    [self reload];
}

#pragma mark - Public Methods

- (void)display:(NSArray *)sections headers:(NSArray *)headers {
    self.rows = sections;
    self.headers = headers;
    [self.refreshControl endRefreshing];
    [self.tableView reloadData];
}

- (void)reload {
    [self.refreshControl endRefreshing];
}

- (void)event:(NSString *)event data:(NSDictionary *)data {
    if ([event isEqual:@"auth.ok"])
        [self reload];
}

- (void)showError:(NSString *)message {
    [self.refreshControl endRefreshing];
    if (!message.length || self.presentedViewController || !self.view.window)
        return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Couldn’t complete request"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)ask:(NSString *)title placeholder:(NSString *)placeholder submit:(void (^)(NSString *))submit {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = placeholder;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    UITextField *field = alert.textFields.firstObject;
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert
        addAction:[UIAlertAction
                      actionWithTitle:@"Done"
                                style:UIAlertActionStyleDefault
                              handler:^(UIAlertAction *action) {
                                  NSString *value = [field.text
                                      stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                                  if (value.length)
                                      submit(value);
                              }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentMenu:(UIAlertController *)menu {
    [menu addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    menu.popoverPresentationController.sourceView = self.view;
    menu.popoverPresentationController.sourceRect = self.view.bounds;
    [self presentViewController:menu animated:YES completion:nil];
}

- (void)join:(NSDictionary *)params create:(BOOL)create {
    [SCListeningSession.shared enter:params
                              create:create
                          completion:^(NSDictionary *result, NSString *error) {
                              if (error)
                                  [self showError:error];
                              else if (self.navigationController.topViewController == self)
                                  [self.navigationController pushViewController:[SCRoomViewController new]
                                                                       animated:YES];
                          }];
}

#pragma mark - Delegate / DataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.rows.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.rows[section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.headers[section];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"social"];
    if (!cell)
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"social"];
    SCSocialRow *row = self.rows[path.section][path.row];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = row.title;
    content.secondaryText = row.detail;
    content.textProperties.numberOfLines = 0;
    content.secondaryTextProperties.numberOfLines = 0;
    content.image = row.symbol ? [UIImage systemImageNamed:row.symbol] : nil;
    content.imageProperties.tintColor = UIColor.systemGreenColor;
    cell.contentConfiguration = content;
    cell.accessoryType = row.action ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    cell.selectionStyle = row.action ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    SCSocialRow *row = self.rows[path.section][path.row];
    if (row.action)
        row.action();
}

#pragma mark - Private Methods

- (void)receive:(NSNotification *)note {
    if (self.navigationController.topViewController == self)
        [self event:note.userInfo[@"event"] data:note.userInfo[@"data"]];
}
@end
