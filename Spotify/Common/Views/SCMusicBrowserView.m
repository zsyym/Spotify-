#import "SCMusicBrowserView.h"

@interface SCMusicBrowserView ()

@property (nonatomic, strong) UIView *fieldSurface;
@property (nonatomic, strong) UIImageView *searchIcon;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) UIStackView *pills;

@end

@implementation SCMusicBrowserView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

#pragma mark - Public Methods

- (UIButton *)iconButton:(NSString *)symbol label:(NSString *)label {
    return [SCIcon iconButtonWithSymbol:symbol
                              pointSize:18
                                 weight:UIImageSymbolWeightMedium
                              tintColor:SCColor.textPrimary
                     accessibilityLabel:label];
}

- (void)installFilters:(NSArray<NSString *> *)titles {
    for (NSString *title in titles) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
        config.title = title;
        config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        config.contentInsets = NSDirectionalEdgeInsetsMake(7, 15, 7, 15);
        button.configuration = config;
        button.titleLabel.adjustsFontForContentSizeCategory = YES;
        button.configurationUpdateHandler = ^(UIButton *sender) {
            UIButtonConfiguration *style = sender.configuration;
            style.baseForegroundColor = sender.selected ? SCColor.deepBackground : SCColor.textPrimary;
            style.background.backgroundColor = sender.selected ? SCColor.primaryGreen : SCColor.surface;
            style.background.strokeColor = sender.selected ? UIColor.clearColor : SCColor.hairline;
            style.background.strokeWidth = sender.selected ? 0.0 : 0.75;
            style.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
                NSMutableDictionary *attrs = incoming.mutableCopy;
                attrs[NSFontAttributeName] = [SCTypography scaledFontOfSize:13 weight:UIFontWeightSemibold];
                return attrs;
            };
            sender.configuration = style;
            sender.accessibilityTraits =
                UIAccessibilityTraitButton | (sender.selected ? UIAccessibilityTraitSelected : 0);
        };
        [button addTarget:self action:@selector(tapFilter:) forControlEvents:UIControlEventTouchUpInside];
        [self.pills addArrangedSubview:button];
    }
}

- (void)selectFilter:(nullable NSString *)title {
    for (UIButton *button in self.pills.arrangedSubviews) {
        button.selected = title.length > 0 && [button.configuration.title isEqual:title];
    }
}

- (void)setSearchFocused:(BOOL)focused {
    UIColor *borderColor = focused ? [UIColor colorWithWhite:1.0 alpha:0.28] : SCColor.hairline;
    UIColor *iconColor = focused ? SCColor.textPrimary : SCColor.textSecondary;
    dispatch_block_t updates = ^{
        self.fieldSurface.layer.borderColor = borderColor.CGColor;
        self.fieldSurface.backgroundColor = focused ? SCColor.surfaceElevated : SCColor.surface;
        self.searchIcon.tintColor = iconColor;
    };
    if ([SCAnimation reduceMotionEnabled]) {
        updates();
    } else {
        [UIView animateWithDuration:SCAnimationDurationFast animations:updates];
    }
}

- (void)setPlaceholderText:(NSString *)placeholder {
    self.field.attributedPlaceholder = [[NSAttributedString alloc]
        initWithString:placeholder ?: @""
            attributes:@{
                NSForegroundColorAttributeName : SCColor.textTertiary,
                NSFontAttributeName : [SCTypography scaledFontOfSize:15 weight:UIFontWeightRegular]
            }];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = SCColor.background;
    self.tintColor = SCColor.primaryGreen;

    _heading = [SCTypography labelWithFont:SCTypography.pageTitle color:SCColor.textPrimary lines:1];
    _heading.adjustsFontSizeToFitWidth = YES;
    _heading.minimumScaleFactor = 0.75;
    _heading.accessibilityTraits = UIAccessibilityTraitHeader;

    _headingRow = [[UIStackView alloc] initWithArrangedSubviews:@[ _heading ]];
    _headingRow.alignment = UIStackViewAlignmentCenter;
    _headingRow.spacing = SCSpacingSM;

    _field = [UITextField new];
    _field.backgroundColor = UIColor.clearColor;
    _field.textColor = SCColor.textPrimary;
    _field.tintColor = SCColor.primaryGreen;
    _field.font = [SCTypography scaledFontOfSize:15 weight:UIFontWeightMedium];
    _field.clearButtonMode = UITextFieldViewModeWhileEditing;
    _field.autocorrectionType = UITextAutocorrectionTypeNo;
    _field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _field.returnKeyType = UIReturnKeySearch;

    self.searchIcon = [[UIImageView alloc] initWithImage:[SCIcon symbolNamed:@"magnifyingglass"
                                                                   pointSize:16
                                                                      weight:UIImageSymbolWeightMedium]];
    self.searchIcon.tintColor = SCColor.textSecondary;
    self.searchIcon.contentMode = UIViewContentModeCenter;
    self.searchIcon.userInteractionEnabled = NO;

    self.fieldSurface = [UIView new];
    self.fieldSurface.backgroundColor = SCColor.surface;
    self.fieldSurface.layer.cornerRadius = SCCornerRadiusMD;
    self.fieldSurface.layer.borderWidth = 0.75;
    self.fieldSurface.layer.borderColor = SCColor.hairline.CGColor;
    [self.fieldSurface addSubview:_field];
    [self.fieldSurface addSubview:self.searchIcon];

    _cancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_cancelButton setTitle:@"Cancel" forState:UIControlStateNormal];
    _cancelButton.titleLabel.font = [SCTypography scaledFontOfSize:15 weight:UIFontWeightMedium];
    _cancelButton.tintColor = SCColor.textSecondary;
    [_cancelButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *search = [[UIStackView alloc] initWithArrangedSubviews:@[ self.fieldSurface, _cancelButton ]];
    search.spacing = SCSpacingSM;
    _searchRow = search;

    _filterStrip = [UIScrollView new];
    _filterStrip.showsHorizontalScrollIndicator = NO;
    self.pills = [UIStackView new];
    self.pills.spacing = SCSpacingXS;
    [_filterStrip addSubview:self.pills];

    _sectionTitle = [SCTypography labelWithFont:SCTypography.sectionTitle color:SCColor.textPrimary lines:1];
    _sectionTitle.accessibilityTraits = UIAccessibilityTraitHeader;

    _toolsRow = [[UIStackView alloc] initWithArrangedSubviews:@[ _sectionTitle ]];
    _toolsRow.alignment = UIStackViewAlignmentCenter;

    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.minimumInteritemSpacing = SCSpacingSM;
    layout.minimumLineSpacing = SCSpacingSM;
    _collection = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    _collection.backgroundColor = UIColor.clearColor;
    _collection.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _collection.alwaysBounceVertical = YES;
    _collection.showsVerticalScrollIndicator = NO;
    _collection.contentInset = UIEdgeInsetsMake(SCSpacingXXS, 0, SCSpacingXL, 0);

    _emptyLabel = [SCTypography labelWithFont:SCTypography.body color:SCColor.textSecondary lines:0];
    _emptyLabel.textAlignment = NSTextAlignmentCenter;

    _stateView = [SCStateView new];
    _collection.backgroundView = _stateView;

    self.stack =
        [[UIStackView alloc] initWithArrangedSubviews:@[ _headingRow, search, _filterStrip, _toolsRow, _collection ]];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.spacing = SCSpacingSM;
    [self addSubview:self.stack];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.searchIcon mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.centerY.equalTo(self.fieldSurface);
        make.width.mas_equalTo(40);
    }];
    [self.field mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.searchIcon.mas_trailing);
        make.trailing.equalTo(self.fieldSurface).offset(-SCSpacingXS);
        make.top.bottom.equalTo(self.fieldSurface);
    }];
    [self.stack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft).offset(SCPageHorizontalMargin);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight).offset(-SCPageHorizontalMargin);
        make.top.equalTo(self.mas_safeAreaLayoutGuideTop).offset(SCSpacingXS);
        make.bottom.lessThanOrEqualTo(self.mas_safeAreaLayoutGuideBottom);
        make.bottom.lessThanOrEqualTo(SCGuideAttribute(self.keyboardLayoutGuide, NSLayoutAttributeTop));
        make.bottom.equalTo(self.mas_safeAreaLayoutGuideBottom).priorityHigh();
    }];
    [self.headingRow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(44);
    }];
    [self.searchRow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(44).priority(999);
    }];
    [self.filterStrip mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(36).priority(999);
    }];
    [self.pills mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(SCGuideAttribute(self.filterStrip.contentLayoutGuide, NSLayoutAttributeLeading));
        make.trailing.equalTo(SCGuideAttribute(self.filterStrip.contentLayoutGuide, NSLayoutAttributeTrailing));
        make.top.equalTo(SCGuideAttribute(self.filterStrip.contentLayoutGuide, NSLayoutAttributeTop));
        make.bottom.equalTo(SCGuideAttribute(self.filterStrip.contentLayoutGuide, NSLayoutAttributeBottom));
        make.height.equalTo(SCGuideAttribute(self.filterStrip.frameLayoutGuide, NSLayoutAttributeHeight));
    }];
}

#pragma mark - Actions

- (void)tapFilter:(UIButton *)sender {
    [SCAnimation selectionChanged];
    if (self.filterAction) {
        self.filterAction(sender.configuration.title);
    }
}

@end
