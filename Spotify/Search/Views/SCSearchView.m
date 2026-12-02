#import "SCSearchView.h"

@interface SCSearchView ()

@property (nonatomic, strong) UIActivityIndicatorView *statusSpinner;

@end

@implementation SCSearchView

#pragma mark - Public Methods

- (void)setStatusTitle:(nullable NSString *)title loading:(BOOL)loading enabled:(BOOL)enabled {
    BOOL visible = title.length > 0;
    self.statusButton.hidden = !visible;
    self.statusButton.enabled = enabled;
    if (visible) {
        UIButtonConfiguration *config = self.statusButton.configuration;
        config.title = title;
        config.showsActivityIndicator = loading;
        config.baseForegroundColor = enabled ? SCColor.primaryGreen : SCColor.textSecondary;
        config.background.backgroundColor =
            enabled ? [SCColor.primaryGreen colorWithAlphaComponent:0.12] : SCColor.surface;
        self.statusButton.configuration = config;
    }
}

#pragma mark - UI Setup

- (void)setupUI {
    [super setupUI];
    self.heading.text = @"Search";
    [self setPlaceholderText:@"What do you want to listen to?"];
    self.field.accessibilityLabel = @"Search music";
    self.sectionTitle.text = @"Browse All";
    [self installFilters:@[ @"Songs", @"Artists", @"Albums", @"Playlists" ]];

    _historyButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *historyConfig = [UIButtonConfiguration plainButtonConfiguration];
    historyConfig.title = @"Recent";
    historyConfig.image = [SCIcon symbolNamed:@"clock.arrow.circlepath"
                                    pointSize:13
                                       weight:UIImageSymbolWeightSemibold];
    historyConfig.imagePadding = 6;
    historyConfig.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    historyConfig.baseForegroundColor = SCColor.textPrimary;
    historyConfig.background.backgroundColor = SCColor.surface;
    historyConfig.background.strokeColor = SCColor.hairline;
    historyConfig.background.strokeWidth = 0.75;
    historyConfig.contentInsets = NSDirectionalEdgeInsetsMake(7, 12, 7, 12);
    historyConfig.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *attrs = incoming.mutableCopy;
        attrs[NSFontAttributeName] = [SCTypography scaledFontOfSize:13 weight:UIFontWeightSemibold];
        return attrs;
    };
    _historyButton.configuration = historyConfig;
    _historyButton.showsMenuAsPrimaryAction = YES;
    [_historyButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.headingRow addArrangedSubview:_historyButton];

    _statusButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *statusConfig = [UIButtonConfiguration plainButtonConfiguration];
    statusConfig.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    statusConfig.imagePadding = 8;
    statusConfig.contentInsets = NSDirectionalEdgeInsetsMake(10, 18, 10, 18);
    statusConfig.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *attrs = incoming.mutableCopy;
        attrs[NSFontAttributeName] = [SCTypography scaledFontOfSize:13 weight:UIFontWeightSemibold];
        return attrs;
    };
    _statusButton.configuration = statusConfig;
    _statusButton.hidden = YES;
    [(UIStackView *)self.collection.superview addArrangedSubview:_statusButton];

    _trendingButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _suggestionsButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.trendingButton setTitle:@"Loading trends…" forState:UIControlStateNormal];
    [self.suggestionsButton setTitle:@"Suggestions" forState:UIControlStateNormal];
    self.trendingButton.tintColor = SCColor.primaryGreen;
    self.suggestionsButton.tintColor = SCColor.textSecondary;
    self.suggestionsButton.hidden = YES;
    [self.toolsRow addArrangedSubview:self.trendingButton];
    [self.toolsRow addArrangedSubview:self.suggestionsButton];
    self.cancelButton.hidden = YES;
    self.filterStrip.hidden = YES;
}

@end
