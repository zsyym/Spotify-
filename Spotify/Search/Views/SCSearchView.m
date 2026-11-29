#import "SCSearchView.h"
@implementation SCSearchView

#pragma mark - UI Setup

- (void)setupUI {
    [super setupUI];
    self.heading.text = @"Search";
    self.field.placeholder = @"What do you want to listen to?";
    self.field.accessibilityLabel = @"Search music";
    self.sectionTitle.text = @"Browse All";
    [self installFilters:@[ @"Songs", @"Artists", @"Albums", @"Playlists" ]];
    _historyButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_historyButton setTitle:@"History" forState:UIControlStateNormal];
    _historyButton.showsMenuAsPrimaryAction = YES;
    [self.headingRow addArrangedSubview:_historyButton];
    _statusButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [(UIStackView *)self.collection.superview addArrangedSubview:_statusButton];
    self.cancelButton.hidden = YES;
    self.filterStrip.hidden = YES;
}

@end
