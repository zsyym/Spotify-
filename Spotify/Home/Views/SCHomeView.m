#import "SCHomeView.h"
#import "SCHomeHeaderView.h"
#import "SCHomePlaylistCell.h"
#import "SCHomeSectionHeaderView.h"
#import "SCHomeShortcutCell.h"
#import "SCMusicStyle.h"
#import "SCTrackCell.h"

@interface SCHomeView ()

@property (nonatomic, copy) NSArray<SCHomeSectionModel *> *sections;

@end

@implementation SCHomeView

#pragma mark - Lifecycle

+ (Class)layerClass {
    return CAGradientLayer.class;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) {
        return nil;
    }
    _sections = @[];
    [self setupUI];
    [self setupConstraints];
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (![previousTraitCollection.preferredContentSizeCategory
            isEqualToString:self.traitCollection.preferredContentSizeCategory]) {
        [self.collectionView.collectionViewLayout invalidateLayout];
    }
}

#pragma mark - Public Methods

- (void)showSections:(NSArray<SCHomeSectionModel *> *)sections {
    BOOL onlyRecommendationsChanged = self.sections.count > 0 && self.sections.count == sections.count;
    for (NSUInteger i = 0; onlyRecommendationsChanged && i + 1 < sections.count; i++) {
        SCHomeSectionModel *old = self.sections[i];
        SCHomeSectionModel *updated = sections[i];
        onlyRecommendationsChanged =
            old.kind == updated.kind && [old.title isEqual:updated.title] && [old.items isEqual:updated.items];
    }
    self.sections = [sections copy];
    if (onlyRecommendationsChanged) {
        [UIView performWithoutAnimation:^{
            [self.collectionView reloadSections:[NSIndexSet indexSetWithIndex:sections.count - 1]];
        }];
    } else {
        [self.collectionView reloadData];
    }
    [self.collectionView.collectionViewLayout invalidateLayout];
}

- (void)updateScrollProgress {
    CGFloat offsetY = MAX(0.0, self.collectionView.contentOffset.y);
    [self.headerView updateScrollProgress:offsetY / 24.0];
}

#pragma mark - UI Setup

- (void)setupUI {
    CAGradientLayer *gradient = (CAGradientLayer *)self.layer;
    gradient.colors = @[ (id)[SCColor colorWithHex:0x14261D].CGColor, (id)SCColor.background.CGColor ];
    gradient.locations = @[ @0.0, @0.34 ];

    __weak typeof(self) weakSelf = self;
    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc]
        initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger index,
                                                             id<NSCollectionLayoutEnvironment> environment) {
            return [weakSelf sectionLayoutAtIndex:index environment:environment];
        }];
    _collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    _collectionView.backgroundColor = UIColor.clearColor;
    _collectionView.alwaysBounceVertical = YES;
    _collectionView.contentInset = UIEdgeInsetsMake(SCSpacingXS, 0, SCSpacingXL, 0);
    UIRefreshControl *refresh = [UIRefreshControl new];
    refresh.tintColor = SCColor.textSecondary;
    _collectionView.refreshControl = refresh;
    _collectionView.showsVerticalScrollIndicator = NO;
    [_collectionView registerClass:SCHomeShortcutCell.class forCellWithReuseIdentifier:@"shortcut"];
    [_collectionView registerClass:SCHomePlaylistCell.class forCellWithReuseIdentifier:@"card"];
    [_collectionView registerClass:SCTrackCell.class forCellWithReuseIdentifier:@"track"];
    [_collectionView registerClass:SCHomeSectionHeaderView.class
        forSupplementaryViewOfKind:UICollectionElementKindSectionHeader
               withReuseIdentifier:@"title"];
    [self addSubview:_collectionView];

    _headerView = [SCHomeHeaderView new];
    [self addSubview:_headerView];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.headerView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.leading.trailing.equalTo(self);
    }];
    [self.collectionView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.headerView.mas_bottom);
        make.leading.trailing.equalTo(self);
        make.bottom.equalTo(self.mas_safeAreaLayoutGuideBottom);
    }];
}

#pragma mark - Private Methods

- (NSCollectionLayoutSection *)sectionLayoutAtIndex:(NSInteger)index
                                        environment:(id<NSCollectionLayoutEnvironment>)environment {
    if (index >= (NSInteger)self.sections.count) {
        return nil;
    }
    SCHomeSectionKind kind = self.sections[index].kind;
    BOOL featured = (kind == SCHomeSectionKindPlaylists && index == (NSInteger)self.sections.count - 1);
    CGFloat availableWidth = environment.container.effectiveContentSize.width - SCPageHorizontalMargin * 2;
    NSCollectionLayoutGroup *group;

    if (kind == SCHomeSectionKindShortcuts) {
        BOOL largeText =
            UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
        NSInteger columns = availableWidth < 340 && largeText ? 1 : 2;
        CGFloat height = MAX(56.0, [SCTypography scaledFontOfSize:13 weight:UIFontWeightSemibold].lineHeight * 2 + 16);
        NSCollectionLayoutItem *item = [NSCollectionLayoutItem
            itemWithLayoutSize:[NSCollectionLayoutSize
                                   sizeWithWidthDimension:[NSCollectionLayoutDimension
                                                              fractionalWidthDimension:1.0 / columns]
                                          heightDimension:[NSCollectionLayoutDimension fractionalHeightDimension:1]]];
        group = [NSCollectionLayoutGroup
            horizontalGroupWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension
                                                                                             fractionalWidthDimension:1]
                                                                         heightDimension:[NSCollectionLayoutDimension
                                                                                             absoluteDimension:height]]
                                  subitem:item
                                    count:columns];
        group.interItemSpacing = [NSCollectionLayoutSpacing fixedSpacing:10];
    } else if (kind == SCHomeSectionKindTracks) {
        CGFloat height = MAX(62.0, SCTypography.rowTitle.lineHeight + SCTypography.caption.lineHeight + 20);
        NSCollectionLayoutItem *item = [NSCollectionLayoutItem
            itemWithLayoutSize:[NSCollectionLayoutSize
                                   sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                          heightDimension:[NSCollectionLayoutDimension fractionalHeightDimension:1]]];
        group = [NSCollectionLayoutGroup
            verticalGroupWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension
                                                                                           fractionalWidthDimension:1]
                                                                       heightDimension:[NSCollectionLayoutDimension
                                                                                           absoluteDimension:height]]
                               subitems:@[ item ]];
    } else {
        CGFloat baseWidth = featured ? 188.0 : (kind == SCHomeSectionKindAlbums ? 132.0 : 156.0);
        CGFloat width = MIN(baseWidth, availableWidth * 0.64);
        UIFont *titleFont =
            featured ? [SCTypography scaledFontOfSize:15 weight:UIFontWeightSemibold] : SCTypography.cardTitle;
        CGFloat height = width + 14 + titleFont.lineHeight * 2 + SCTypography.caption.lineHeight * 2 + 4;
        NSCollectionLayoutItem *item = [NSCollectionLayoutItem
            itemWithLayoutSize:[NSCollectionLayoutSize
                                   sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                          heightDimension:[NSCollectionLayoutDimension fractionalHeightDimension:1]]];
        group = [NSCollectionLayoutGroup
            horizontalGroupWithLayoutSize:[NSCollectionLayoutSize
                                              sizeWithWidthDimension:[NSCollectionLayoutDimension
                                                                         absoluteDimension:width]
                                                     heightDimension:[NSCollectionLayoutDimension
                                                                         absoluteDimension:ceil(height)]]
                                 subitems:@[ item ]];
    }

    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:group];
    CGFloat bottomInset = kind == SCHomeSectionKindShortcuts ? SCSpacingLG : SCSpacingXL;
    section.contentInsets = NSDirectionalEdgeInsetsMake(0, SCPageHorizontalMargin, bottomInset, SCPageHorizontalMargin);
    section.interGroupSpacing = kind == SCHomeSectionKindTracks ? 4 : (kind == SCHomeSectionKindShortcuts ? 10 : 14);
    if (kind == SCHomeSectionKindPlaylists || kind == SCHomeSectionKindAlbums) {
        section.orthogonalScrollingBehavior =
            UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuousGroupLeadingBoundary;
    }
    if (kind != SCHomeSectionKindShortcuts) {
        UIFont *headerFont = SCTypography.sectionTitle;
        CGRect titleBounds = [self.sections[index].title boundingRectWithSize:CGSizeMake(availableWidth, CGFLOAT_MAX)
                                                                      options:NSStringDrawingUsesLineFragmentOrigin
                                                                   attributes:@{NSFontAttributeName : headerFont}
                                                                      context:nil];
        CGFloat headerHeight = ceil(MIN(titleBounds.size.height, headerFont.lineHeight * 2)) + 24;
        NSCollectionLayoutBoundarySupplementaryItem *header = [NSCollectionLayoutBoundarySupplementaryItem
            boundarySupplementaryItemWithLayoutSize:[NSCollectionLayoutSize
                                                        sizeWithWidthDimension:[NSCollectionLayoutDimension
                                                                                   fractionalWidthDimension:1]
                                                               heightDimension:[NSCollectionLayoutDimension
                                                                                   estimatedDimension:headerHeight]]
                                        elementKind:UICollectionElementKindSectionHeader
                                          alignment:NSRectAlignmentTop];
        section.boundarySupplementaryItems = @[ header ];
    }
    return section;
}

@end
