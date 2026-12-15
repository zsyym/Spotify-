#import "SCListeningReportViewController.h"
#import "SCLibrarySync.h"
#import "SCAccountClient.h"

@interface SCListeningReportViewController ()
@property (nonatomic, strong) UISegmentedControl *period;
@property (nonatomic, assign) NSUInteger revision;
@end

@implementation SCListeningReportViewController

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.period = [[UISegmentedControl alloc] initWithItems:@[ @"Day", @"Week", @"Month" ]];
    self.period.selectedSegmentIndex = 0;
    [self.period addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
    self.navigationItem.titleView = self.period;
}

#pragma mark - Public Methods

- (void)reload {
    if (!SCAccountClient.shared.hasSession) {
        [self display:@[ @[] ] headers:@[ @"Sign in to see your report" ]];
        return;
    }
    NSUInteger revision = ++self.revision;
    NSString *scope = @[ @"day", @"week", @"month" ][self.period.selectedSegmentIndex];
    NSString *path = [@"v1/me/report?period=" stringByAppendingString:scope];
    [SCAccountClient.shared authorizedRequest:path
                                       method:@"GET"
                                         body:nil
                                   completion:^(NSDictionary *report, NSString *error) {
                                       if (revision != self.revision)
                                           return;
                                       if (error) {
                                           [self display:@[ @[] ] headers:@[ error ]];
                                           return;
                                       }
                                       NSArray *resources = [report[@"tracks"] valueForKey:@"resource"];
                                       [SCLibrarySync.shared resolveTrackResources:resources
                                                                        completion:^(NSDictionary *titles) {
                                                                            if (revision == self.revision)
                                                                                [self showReport:report titles:titles];
                                                                        }];
                                   }];
}

#pragma mark - Private Methods

- (void)showReport:(NSDictionary *)report titles:(NSDictionary *)titles {
    SCSocialRow *total = [SCSocialRow title:[self summary:report]
                                     detail:@"Completed plays · UTC"
                                     symbol:@"clock"
                                     action:nil];
    NSMutableArray *sections = [NSMutableArray arrayWithObject:@[ total ]];
    NSMutableArray *headers = [NSMutableArray
        arrayWithObject:[report[@"plays"] integerValue] ? @"Listening time" : @"No completed plays yet"];
    for (NSString *key in @[ @"tracks", @"artists" ]) {
        NSMutableArray *rows = [NSMutableArray array];
        BOOL track = [key isEqual:@"tracks"];
        for (NSDictionary *item in report[key]) {
            NSString *title = item[@"resource"];
            if (track)
                title = titles[title] ?: title;
            [rows addObject:[SCSocialRow title:title
                                        detail:[self summary:item]
                                        symbol:track ? @"music.note" : @"person"
                                        action:nil]];
        }
        if (!rows.count)
            continue;
        [sections addObject:rows];
        [headers addObject:track ? @"Top tracks" : @"Top artists"];
    }
    [self display:sections headers:headers];
}

- (NSString *)summary:(NSDictionary *)row {
    long long seconds = [row[@"listened_ms"] longLongValue] / 1000;
    return [NSString stringWithFormat:@"%lldh %02lldm %02llds · %@ plays",
                                      seconds / 3600,
                                      seconds / 60 % 60,
                                      seconds % 60,
                                      row[@"plays"]];
}
@end
