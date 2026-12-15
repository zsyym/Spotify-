#import "SCPlaylistDetailView.h"
#import "SCMusicStyle.h"
#import "SCPlaylistHeaderView.h"
#import "SCPlaylistTrackCell.h"

@interface SCPlaylistDetailView ()

@property (nonatomic, strong) UIVisualEffectView *barBlur;
@property (nonatomic, strong) UIView *barTint;
@property (nonatomic, strong) UIView *barDivider;
@property (nonatomic, strong) UILabel *navigationTitle;
@property (nonatomic, strong) UIColor *ambientColor;
@property (nonatomic, assign) NSUInteger ambientToken;

@end

@implementation SCPlaylistDetailView

#pragma mark - Lifecycle

+ (Class)layerClass {
    return CAGradientLayer.class;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _ambientColor = [SCGradient defaultAmbientColor];
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self updateNavigationAppearance];
}

- (void)safeAreaInsetsDidChange {
    [super safeAreaInsetsDidChange];
    for (SCPlaylistHeaderView *header in
         [self.collectionView visibleSupplementaryViewsOfKind:UICollectionElementKindSectionHeader]) {
        [header updateTopInset:self.headerTopInset];
    }
    [self.collectionView.collectionViewLayout invalidateLayout];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (![previousTraitCollection.preferredContentSizeCategory
            isEqualToString:self.traitCollection.preferredContentSizeCategory]) {
        [self.collectionView.collectionViewLayout invalidateLayout];
    }
}

#pragma mark - Public Methods

- (CGFloat)headerTopInset {
    return self.safeAreaInsets.top + 52.0;
}

- (void)showStatus:(NSString *)title actionable:(BOOL)actionable {
    BOOL loading = [title containsString:@"…"] || [title containsString:@"..."];
    [self showStatus:title loading:loading actionable:actionable];
}

- (void)showStatus:(NSString *)title loading:(BOOL)loading actionable:(BOOL)actionable {
    BOOL visible = title.length > 0;
    self.statusButton.hidden = !visible;
    self.statusButton.enabled = actionable;
    if (visible) {
        UIButtonConfiguration *config = self.statusButton.configuration;
        config.title = title;
        config.showsActivityIndicator = loading;
        if (actionable) {
            config.baseForegroundColor = SCColor.primaryGreen;
            config.background.backgroundColor = [SCColor.primaryGreen colorWithAlphaComponent:0.14];
            config.background.strokeColor = [SCColor.primaryGreen colorWithAlphaComponent:0.25];
            config.background.strokeWidth = 0.75;
            config.contentInsets = NSDirectionalEdgeInsetsMake(8, 18, 8, 18);
        } else if (loading) {
            config.baseForegroundColor = SCColor.textSecondary;
            config.background.backgroundColor = SCColor.surface;
            config.background.strokeColor = SCColor.hairline;
            config.background.strokeWidth = 0.5;
            config.contentInsets = NSDirectionalEdgeInsetsMake(8, 16, 8, 16);
        } else {
            config.baseForegroundColor = SCColor.textTertiary;
            config.background.backgroundColor = UIColor.clearColor;
            config.background.strokeColor = UIColor.clearColor;
            config.background.strokeWidth = 0.0;
            config.contentInsets = NSDirectionalEdgeInsetsMake(4, 12, 4, 12);
        }
        self.statusButton.configuration = config;
    }
    CGFloat targetHeight = !visible ? 0.0 : ((actionable || loading) ? 38.0 : 26.0);
    CGFloat bottomSpacing = visible ? SCSpacingXS : 0.0;
    [self.statusButton mas_updateConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(targetHeight);
        make.bottom.equalTo(self.mas_safeAreaLayoutGuideBottom).offset(-bottomSpacing);
    }];
}

- (void)setPlaylistTitle:(NSString *)title {
    self.navigationTitle.text = title;
}

- (void)updateAmbientColorFromImage:(UIImage *)image cacheKey:(NSString *)cacheKey {
    NSUInteger token = ++self.ambientToken;
    __weak typeof(self) weakSelf = self;
    [SCGradient extractAmbientColorFromImage:image
                                    cacheKey:cacheKey
                                  completion:^(UIColor *color) {
                                      __strong typeof(weakSelf) self = weakSelf;
                                      if (!self || self.ambientToken != token) {
                                          return;
                                      }
                                      self.ambientColor = color;
                                      [SCGradient applyThreeStopAmbientGradientToLayer:(CAGradientLayer *)self.layer
                                                                              topColor:color
                                                                           bottomColor:SCColor.background
                                                                              animated:YES];
                                      self.barTint.backgroundColor = [color colorWithAlphaComponent:0.55];
                                  }];
}

- (void)updateNavigationAppearance {
    UICollectionView *collection = self.collectionView;
    SCPlaylistHeaderView *header = (SCPlaylistHeaderView *)[collection
        supplementaryViewForElementKind:UICollectionElementKindSectionHeader
                            atIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    [header applyScrollOffset:collection.contentOffset.y];

    CGFloat barBottom = CGRectGetMaxY(self.barBlur.frame);
    CGFloat progress = 0.0;
    if (collection.contentOffset.y > 0) {
        if (header) {
            CGFloat remaining = [header titleBottomInView:self] - barBottom;
            progress = MAX(0.0, MIN(1.0, 1.0 - remaining / 40.0));
        } else {
            progress = 1.0;
        }
    }
    self.barBlur.alpha = progress;
    self.barTint.alpha = progress;
    self.barDivider.alpha = progress;
    self.navigationTitle.alpha = progress;
    if (![SCAnimation reduceMotionEnabled]) {
        self.navigationTitle.transform = CGAffineTransformMakeTranslation(0, (1.0 - progress) * 4.0);
    } else {
        self.navigationTitle.transform = CGAffineTransformIdentity;
    }
    self.navigationTitle.accessibilityElementsHidden = progress < 0.85;
}

#pragma mark - UI Setup

- (void)setupUI {
    [SCGradient applyThreeStopAmbientGradientToLayer:(CAGradientLayer *)self.layer
                                            topColor:self.ambientColor
                                         bottomColor:SCColor.background
                                            animated:NO];

    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc]
        initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger section,
                                                             id<NSCollectionLayoutEnvironment> environment) {
            CGFloat lines = SCTypography.rowTitle.lineHeight + SCTypography.caption.lineHeight;
            NSCollectionLayoutDimension *width = [NSCollectionLayoutDimension fractionalWidthDimension:1];
            NSCollectionLayoutSize *size = [NSCollectionLayoutSize
                sizeWithWidthDimension:width
                       heightDimension:[NSCollectionLayoutDimension absoluteDimension:MAX(64, ceil(lines) + 22)]];
            NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:size];
            NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:size
                                                                                         subitems:@[ item ]];
            NSCollectionLayoutSection *list = [NSCollectionLayoutSection sectionWithGroup:group];
            list.interGroupSpacing = 2;
            NSCollectionLayoutSize *headerSize =
                [NSCollectionLayoutSize sizeWithWidthDimension:width
                                               heightDimension:[NSCollectionLayoutDimension estimatedDimension:520]];
            list.boundarySupplementaryItems = @[ [NSCollectionLayoutBoundarySupplementaryItem
                boundarySupplementaryItemWithLayoutSize:headerSize
                                            elementKind:UICollectionElementKindSectionHeader
                                              alignment:NSRectAlignmentTop] ];
            return list;
        }];

    _collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    _collectionView.backgroundColor = UIColor.clearColor;
    _collectionView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _collectionView.contentInset = UIEdgeInsetsMake(0, 0, SCSpacingLG, 0);
    _collectionView.alwaysBounceVertical = YES;
    _collectionView.showsVerticalScrollIndicator = NO;
    [_collectionView registerClass:SCPlaylistTrackCell.class
        forCellWithReuseIdentifier:NSStringFromClass(SCPlaylistTrackCell.class)];
    [_collectionView registerClass:SCPlaylistHeaderView.class
        forSupplementaryViewOfKind:UICollectionElementKindSectionHeader
               withReuseIdentifier:NSStringFromClass(SCPlaylistHeaderView.class)];
    [self addSubview:_collectionView];

    _statusButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *statusConfig = [UIButtonConfiguration plainButtonConfiguration];
    statusConfig.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    statusConfig.imagePadding = 8;
    statusConfig.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
        NSMutableDictionary *attrs = incoming.mutableCopy;
        attrs[NSFontAttributeName] = [SCTypography scaledFontOfSize:12 weight:UIFontWeightSemibold];
        return attrs;
    };
    _statusButton.configuration = statusConfig;
    _statusButton.hidden = YES;
    [self addSubview:_statusButton];

    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark];
    self.barBlur = [[UIVisualEffectView alloc] initWithEffect:blur];
    self.barBlur.userInteractionEnabled = NO;
    self.barBlur.alpha = 0.0;
    [self addSubview:self.barBlur];

    self.barTint = [UIView new];
    self.barTint.backgroundColor = [self.ambientColor colorWithAlphaComponent:0.55];
    self.barTint.userInteractionEnabled = NO;
    self.barTint.alpha = 0.0;
    [self addSubview:self.barTint];

    self.barDivider = [UIView new];
    self.barDivider.backgroundColor = SCColor.hairline;
    self.barDivider.userInteractionEnabled = NO;
    self.barDivider.alpha = 0.0;
    [self addSubview:self.barDivider];

    self.navigationTitle = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:16 weight:UIFontWeightSemibold]
                                                 color:SCColor.textPrimary
                                                 lines:1];
    self.navigationTitle.textAlignment = NSTextAlignmentCenter;
    self.navigationTitle.alpha = 0.0;
    self.navigationTitle.accessibilityTraits |= UIAccessibilityTraitHeader;
    [self addSubview:self.navigationTitle];

    _backButton = [SCIcon glassCircleButtonWithSymbol:@"chevron.backward" pointSize:16 accessibilityLabel:@"Back"];
    [self addSubview:_backButton];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.backButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft).offset(SCPageHorizontalMargin);
        make.top.equalTo(self.mas_safeAreaLayoutGuideTop).offset(6);
        make.size.mas_equalTo(CGSizeMake(36, 36));
    }];
    [self.barBlur mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.leading.trailing.equalTo(self);
        make.bottom.equalTo(self.backButton).offset(8);
    }];
    [self.barTint mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.barBlur);
    }];
    [self.barDivider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.bottom.equalTo(self.barBlur);
        make.height.mas_equalTo(0.5);
    }];
    [self.navigationTitle mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerY.equalTo(self.backButton);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft).offset(64);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight).offset(-64);
    }];
    [self.statusButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self);
        make.leading.greaterThanOrEqualTo(self).offset(SCPageHorizontalMargin);
        make.trailing.lessThanOrEqualTo(self).offset(-SCPageHorizontalMargin);
        make.bottom.equalTo(self.mas_safeAreaLayoutGuideBottom);
        make.height.mas_equalTo(0);
    }];
    [self.collectionView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight);
        make.bottom.equalTo(self.statusButton.mas_top);
    }];
}

@end
