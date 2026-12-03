#import "SCHomeView.h"
#import "SCHomeHeaderView.h"
#import "SCHomePlaylistCell.h"
#import "SCHomeSectionHeaderView.h"
#import "SCHomeShortcutCell.h"
#import "SCHomeThreeRowColumnCell.h"
#import "SCHomeWaterfallCell.h"
#import "SCMusicStyle.h"

@interface SCHomeView ()

@property (nonatomic, copy) NSArray<SCHomeSectionModel *> *sections;
@property (nonatomic, assign) CGFloat lastTopInset;
@property (nonatomic, assign) CGFloat lastBottomInset;
@property (nonatomic, assign) BOOL didApplyInitialInsets;

@end

@implementation SCHomeView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) {
        return nil;
    }
    _sections = @[];
    [self setupUI];
    [self setupConstraints];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self syncCollectionInsetsIfNeeded];
}

- (void)safeAreaInsetsDidChange {
    [super safeAreaInsetsDidChange];
    [self syncCollectionInsetsIfNeeded];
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
    BOOL allUnchanged = self.sections.count > 0 && self.sections.count == sections.count;
    BOOL onlyLastSectionChanged = allUnchanged;
    for (NSUInteger i = 0; i < sections.count && (allUnchanged || onlyLastSectionChanged); i++) {
        SCHomeSectionModel *old = self.sections[i];
        SCHomeSectionModel *updated = sections[i];
        BOOL same = old.kind == updated.kind && old.loading == updated.loading &&
                    ((old.error == nil) == (updated.error == nil)) && [old.title isEqual:updated.title] &&
                    [old.items isEqual:updated.items];
        allUnchanged = allUnchanged && same;
        if (i + 1 < sections.count) {
            onlyLastSectionChanged = onlyLastSectionChanged && same;
        }
    }
    self.sections = [sections copy];
    if (allUnchanged) {
        return;
    }
    if (onlyLastSectionChanged) {
        [UIView performWithoutAnimation:^{
            [self.collectionView reloadSections:[NSIndexSet indexSetWithIndex:sections.count - 1]];
        }];
    } else {
        [self.collectionView reloadData];
    }
    [self.collectionView.collectionViewLayout invalidateLayout];
}

- (void)updateScrollProgress {
    CGFloat scrolled = self.collectionView.contentOffset.y + self.collectionView.contentInset.top;
    CGFloat progress = MAX(0.0, scrolled) / 36.0;
    [self.headerView updateScrollProgress:progress];
}

- (BOOL)isThreeRowSectionAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)self.sections.count) {
        return NO;
    }
    SCHomeSectionKind kind = self.sections[index].kind;
    return kind == SCHomeSectionKindTracks || kind == SCHomeSectionKindArtists;
}

- (BOOL)isWaterfallSectionAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)self.sections.count) {
        return NO;
    }
    SCHomeSectionModel *section = self.sections[index];
    if (section.kind != SCHomeSectionKindPlaylists) {
        return NO;
    }
    if ([section.title isEqualToString:@"Charts"]) {
        return YES;
    }
    for (NSInteger i = 0; i < index; i++) {
        if (self.sections[i].kind == SCHomeSectionKindPlaylists) {
            return YES;
        }
    }
    return NO;
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = SCColor.background;

    __weak typeof(self) weakSelf = self;
    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc]
        initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger index,
                                                             id<NSCollectionLayoutEnvironment> environment) {
            return [weakSelf sectionLayoutAtIndex:index environment:environment];
        }];
    _collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    _collectionView.backgroundColor = UIColor.clearColor;
    _collectionView.alwaysBounceVertical = YES;
    _collectionView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    UIRefreshControl *refresh = [UIRefreshControl new];
    refresh.tintColor = SCColor.textSecondary;
    _collectionView.refreshControl = refresh;
    _collectionView.showsVerticalScrollIndicator = NO;
    [_collectionView registerClass:SCHomeShortcutCell.class forCellWithReuseIdentifier:@"shortcut"];
    [_collectionView registerClass:SCHomePlaylistCell.class forCellWithReuseIdentifier:@"card"];
    [_collectionView registerClass:SCHomeThreeRowColumnCell.class forCellWithReuseIdentifier:@"threeRow"];
    [_collectionView registerClass:SCHomeWaterfallCell.class forCellWithReuseIdentifier:@"waterfall"];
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
        make.edges.equalTo(self);
    }];
}

#pragma mark - Private Methods

- (void)syncCollectionInsetsIfNeeded {
    CGFloat headerHeight = CGRectGetHeight(self.headerView.bounds);
    if (headerHeight <= 0.0) {
        return;
    }
    CGFloat topInset = headerHeight + SCSpacingXS;
    CGFloat bottomInset = self.safeAreaInsets.bottom + SCSpacingXL;
    if (fabs(topInset - self.lastTopInset) < 0.5 && fabs(bottomInset - self.lastBottomInset) < 0.5) {
        return;
    }
    BOOL atTop = !self.didApplyInitialInsets || fabs(self.collectionView.contentOffset.y + self.lastTopInset) < 2.0;
    self.collectionView.contentInset = UIEdgeInsetsMake(topInset, 0, bottomInset, 0);
    self.collectionView.verticalScrollIndicatorInsets = UIEdgeInsetsMake(topInset, 0, self.safeAreaInsets.bottom, 0);
    self.lastTopInset = topInset;
    self.lastBottomInset = bottomInset;
    if (atTop) {
        self.collectionView.contentOffset = CGPointMake(0, -topInset);
        self.didApplyInitialInsets = YES;
    }
    [self updateScrollProgress];
}

- (NSCollectionLayoutSection *)sectionLayoutAtIndex:(NSInteger)index
                                        environment:(id<NSCollectionLayoutEnvironment>)environment {
    if (index >= (NSInteger)self.sections.count) {
        return nil;
    }
    SCHomeSectionModel *model = self.sections[index];
    SCHomeSectionKind kind = model.kind;
    BOOL threeRow = [self isThreeRowSectionAtIndex:index];
    BOOL waterfall = [self isWaterfallSectionAtIndex:index];
    CGFloat availableWidth = MAX(200.0, environment.container.effectiveContentSize.width - SCPageHorizontalMargin * 2);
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
    } else if (threeRow) {
        NSInteger itemCount = (NSInteger)model.items.count;
        if (itemCount == 0) {
            group = [self emptyPlaceholderGroup];
        } else {
            NSInteger rowsInColumn = MIN(3, itemCount);
            CGFloat groupHeight = rowsInColumn * SCHomeThreeRowHeight;
            CGFloat groupWidth = itemCount > 3 ? floor(availableWidth * 0.89) : availableWidth;
            NSCollectionLayoutItem *item = [NSCollectionLayoutItem
                itemWithLayoutSize:[NSCollectionLayoutSize
                                       sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                              heightDimension:[NSCollectionLayoutDimension
                                                                  fractionalHeightDimension:1]]];
            group = [NSCollectionLayoutGroup
                horizontalGroupWithLayoutSize:[NSCollectionLayoutSize
                                                  sizeWithWidthDimension:[NSCollectionLayoutDimension
                                                                             absoluteDimension:groupWidth]
                                                         heightDimension:[NSCollectionLayoutDimension
                                                                             absoluteDimension:groupHeight]]
                                     subitems:@[ item ]];
        }
    } else if (waterfall) {
        group = [self waterfallGroupForItems:model.items availableWidth:availableWidth];
    } else {
        CGFloat baseWidth = (kind == SCHomeSectionKindAlbums ? 136.0 : 156.0);
        CGFloat width = MIN(baseWidth, availableWidth * 0.64);
        UIFont *titleFont = SCTypography.cardTitle;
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
    if (threeRow) {
        section.interGroupSpacing = 12.0;
        if (model.items.count > 3) {
            section.orthogonalScrollingBehavior = UICollectionLayoutSectionOrthogonalScrollingBehaviorGroupPaging;
        }
    } else if (waterfall) {
        section.interGroupSpacing = 0.0;
    } else if (kind == SCHomeSectionKindShortcuts) {
        section.interGroupSpacing = 10.0;
    } else {
        section.interGroupSpacing = 14.0;
        section.orthogonalScrollingBehavior =
            UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuousGroupLeadingBoundary;
    }

    if (kind != SCHomeSectionKindShortcuts) {
        UIFont *headerFont = SCTypography.sectionTitle;
        CGRect titleBounds = [model.title boundingRectWithSize:CGSizeMake(availableWidth, CGFLOAT_MAX)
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

- (CGFloat)waterfallAspectRatioForItemIndex:(NSInteger)itemIndex {
    static const CGFloat ratios[] = {1.22, 0.90, 1.18, 1.02, 1.14, 0.96};
    NSInteger count = (NSInteger)(sizeof(ratios) / sizeof(ratios[0]));
    return ratios[MAX(0, itemIndex) % count];
}

- (NSCollectionLayoutGroup *)waterfallGroupForItems:(NSArray<id<SCMusicItem>> *)items
                                     availableWidth:(CGFloat)availableWidth {
    NSInteger count = (NSInteger)items.count;
    if (count == 0) {
        return [self emptyPlaceholderGroup];
    }
    CGFloat spacing = 12.0;
    NSMutableArray<NSValue *> *frames = [NSMutableArray arrayWithCapacity:count];
    CGFloat totalHeight = 1.0;

    if (count == 1) {
        CGFloat height = [SCHomeWaterfallCell estimatedHeightForItem:items[0] width:availableWidth aspectRatio:0.56];
        CGRect frame = (CGRect){CGPointZero, CGSizeMake(availableWidth, height)};
        [frames addObject:[NSValue valueWithCGRect:frame]];
        totalHeight = height;
    } else {
        BOOL hasFullWidthFooter = (count % 2 == 1);
        NSInteger gridCount = hasFullWidthFooter ? (count - 1) : count;
        CGFloat columnWidth = floor((availableWidth - spacing) / 2.0);
        CGFloat columnY[2] = {0.0, 0.0};
        NSInteger lastIndexInCol[2] = {-1, -1};
        NSMutableArray<NSNumber *> *textHeights = [NSMutableArray arrayWithCapacity:gridCount];

        for (NSInteger i = 0; i < gridCount - 1; i++) {
            NSInteger col = (columnY[0] <= columnY[1]) ? 0 : 1;
            CGFloat textH = [SCHomeWaterfallCell estimatedTextBlockHeightForItem:items[i] width:columnWidth];
            CGFloat ratio = [self waterfallAspectRatioForItemIndex:i];
            CGFloat height = ceil(columnWidth * ratio) + textH;
            CGFloat x = col * (columnWidth + spacing);
            CGFloat y = columnY[col];
            CGRect frame = (CGRect){CGPointMake(x, y), CGSizeMake(columnWidth, height)};
            [frames addObject:[NSValue valueWithCGRect:frame]];
            [textHeights addObject:@(textH)];
            lastIndexInCol[col] = i;
            columnY[col] = y + height + spacing;
        }

        NSInteger lastIdx = gridCount - 1;
        NSInteger shortCol = (columnY[0] <= columnY[1]) ? 0 : 1;
        NSInteger tallCol = 1 - shortCol;
        CGFloat tallBottom = columnY[tallCol] - spacing;
        CGFloat lastTextH = [SCHomeWaterfallCell estimatedTextBlockHeightForItem:items[lastIdx] width:columnWidth];
        CGFloat minCoverH = ceil(columnWidth * 0.78);
        CGFloat maxCoverH = ceil(columnWidth * 1.42);
        CGFloat desiredHeight = tallBottom - columnY[shortCol];
        CGFloat desiredCoverH = desiredHeight - lastTextH;
        CGFloat lastHeight = desiredHeight;

        if (desiredCoverH < minCoverH) {
            lastHeight = minCoverH + lastTextH;
            CGFloat targetBottom = columnY[shortCol] + lastHeight;
            NSInteger tallIdx = lastIndexInCol[tallCol];
            if (tallIdx >= 0) {
                CGRect tallFrame = frames[tallIdx].CGRectValue;
                tallFrame.size.height += (targetBottom - tallBottom);
                frames[tallIdx] = [NSValue valueWithCGRect:tallFrame];
            }
        } else if (desiredCoverH > maxCoverH) {
            lastHeight = maxCoverH + lastTextH;
            CGFloat shortBottom = columnY[shortCol] + lastHeight;
            NSInteger tallIdx = lastIndexInCol[tallCol];
            if (tallIdx >= 0) {
                CGRect tallFrame = frames[tallIdx].CGRectValue;
                CGFloat tallMinHeight = minCoverH + textHeights[tallIdx].doubleValue;
                CGFloat shrink = tallBottom - shortBottom;
                tallFrame.size.height = MAX(tallMinHeight, tallFrame.size.height - shrink);
                frames[tallIdx] = [NSValue valueWithCGRect:tallFrame];
                lastHeight = MAX(lastHeight, CGRectGetMaxY(tallFrame) - columnY[shortCol]);
            }
        }

        CGRect lastFrame = (CGRect){CGPointMake(shortCol * (columnWidth + spacing), columnY[shortCol]),
                                    CGSizeMake(columnWidth, lastHeight)};
        [frames addObject:[NSValue valueWithCGRect:lastFrame]];

        CGFloat gridBottom = CGRectGetMaxY(lastFrame);
        if (lastIndexInCol[tallCol] >= 0) {
            gridBottom = MAX(gridBottom, CGRectGetMaxY(frames[lastIndexInCol[tallCol]].CGRectValue));
        }

        if (hasFullWidthFooter) {
            CGFloat footerHeight = [SCHomeWaterfallCell estimatedHeightForItem:items[count - 1]
                                                                         width:availableWidth
                                                                   aspectRatio:0.52];
            CGRect footerFrame =
                (CGRect){CGPointMake(0.0, gridBottom + spacing), CGSizeMake(availableWidth, footerHeight)};
            [frames addObject:[NSValue valueWithCGRect:footerFrame]];
            totalHeight = CGRectGetMaxY(footerFrame);
        } else {
            totalHeight = gridBottom;
        }
    }

    NSArray<NSValue *> *capturedFrames = [frames copy];
    NSCollectionLayoutSize *groupSize = [NSCollectionLayoutSize
        sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0]
               heightDimension:[NSCollectionLayoutDimension absoluteDimension:ceil(MAX(1.0, totalHeight))]];
    return [NSCollectionLayoutGroup
        customGroupWithLayoutSize:groupSize
                     itemProvider:^NSArray<NSCollectionLayoutGroupCustomItem *> *(
                         id<NSCollectionLayoutEnvironment> layoutEnvironment) {
                         NSMutableArray<NSCollectionLayoutGroupCustomItem *> *customItems =
                             [NSMutableArray arrayWithCapacity:capturedFrames.count];
                         for (NSValue *value in capturedFrames) {
                             [customItems
                                 addObject:[NSCollectionLayoutGroupCustomItem customItemWithFrame:value.CGRectValue]];
                         }
                         return customItems;
                     }];
}

- (NSCollectionLayoutGroup *)emptyPlaceholderGroup {
    NSCollectionLayoutItem *item = [NSCollectionLayoutItem
        itemWithLayoutSize:[NSCollectionLayoutSize
                               sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0]
                                      heightDimension:[NSCollectionLayoutDimension absoluteDimension:1.0]]];
    return [NSCollectionLayoutGroup
        verticalGroupWithLayoutSize:[NSCollectionLayoutSize
                                        sizeWithWidthDimension:[NSCollectionLayoutDimension
                                                                   fractionalWidthDimension:1.0]
                                               heightDimension:[NSCollectionLayoutDimension absoluteDimension:1.0]]
                           subitems:@[ item ]];
}

@end
