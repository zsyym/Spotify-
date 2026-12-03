#import "SCLibraryView.h"
#import "SCProfileAvatar.h"

@implementation SCLibraryView

#pragma mark - UI Setup

- (void)setupUI {
    [super setupUI];
    self.heading.text = @"Your Library";
    self.heading.font = [SCTypography scaledFontOfSize:26 weight:UIFontWeightBold textStyle:UIFontTextStyleTitle1];

    _avatar = [SCProfileAvatarButton new];
    self.avatar.accessibilityLabel = @"Open sidebar";
    [self.headingRow insertArrangedSubview:self.avatar atIndex:0];

    _searchButton = [SCIcon glassCircleButtonWithSymbol:@"magnifyingglass"
                                              pointSize:15
                                     accessibilityLabel:@"Search your library"];
    _addButton = [SCIcon glassCircleButtonWithSymbol:@"plus" pointSize:16 accessibilityLabel:@"Add to your library"];
    [self.headingRow addArrangedSubview:_searchButton];
    [self.headingRow addArrangedSubview:_addButton];

    self.searchRow.hidden = YES;
    [self setPlaceholderText:@"Search your library"];
    self.field.accessibilityLabel = @"Search your library";

    [self installFilters:@[ @"Songs", @"Playlists", @"Artists", @"Albums", @"Downloaded" ]];
    self.sectionTitle.hidden = YES;

    _sortButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *sortConfig = [UIButtonConfiguration plainButtonConfiguration];
    sortConfig.image = [SCIcon symbolNamed:@"arrow.up.arrow.down" pointSize:12 weight:UIImageSymbolWeightSemibold];
    sortConfig.imagePadding = 6;
    sortConfig.baseForegroundColor = SCColor.textPrimary;
    sortConfig.contentInsets = NSDirectionalEdgeInsetsMake(6, 0, 6, 8);
    sortConfig.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *attrs = incoming.mutableCopy;
        attrs[NSFontAttributeName] = [SCTypography scaledFontOfSize:13 weight:UIFontWeightSemibold];
        return attrs;
    };
    _sortButton.configuration = sortConfig;

    _layoutButton = [SCIcon iconButtonWithSymbol:@"square.grid.2x2"
                                       pointSize:17
                                          weight:UIImageSymbolWeightMedium
                                       tintColor:SCColor.textSecondary
                              accessibilityLabel:@"Show grid"];

    [self.toolsRow addArrangedSubview:_sortButton];
    [self.toolsRow addArrangedSubview:[UIView new]];
    [self.toolsRow addArrangedSubview:_layoutButton];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [super setupConstraints];
    [self.avatar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(36, 36));
    }];
    for (UIButton *button in @[ self.searchButton, self.addButton ]) {
        [button mas_makeConstraints:^(MASConstraintMaker *make) {
            make.size.mas_equalTo(CGSizeMake(36, 36));
        }];
    }
    [self.layoutButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(40, 36));
    }];
}

@end
