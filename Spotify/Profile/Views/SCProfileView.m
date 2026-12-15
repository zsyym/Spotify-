#import "SCProfileView.h"
#import "SCHomeSectionHeaderView.h"
#import "SCMusicItemCell.h"
#import "SCPlayerStyle.h"
#import "SCProfileAvatar.h"
#import "SCProfileHeader.h"

@interface SCProfileView () <UICollectionViewDataSource, UICollectionViewDelegate>

@property (nonatomic, strong) UICollectionView *collection;
@property (nonatomic, strong) UIVisualEffectView *barBlur;
@property (nonatomic, strong) UIView *barDivider;
@property (nonatomic, strong) UILabel *navName;
@property (nonatomic, strong) UIButton *back;
@property (nonatomic, copy) NSArray<NSArray *> *groups;

@end

@implementation SCProfileView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

#pragma mark - Public Methods

- (void)showPreview:(NSArray *)preview following:(NSArray *)following {
    self.groups = @[ @[], preview, @[], following ];
    self.navName.text = SCUser.current.nickname;
    [self.collection reloadData];
    [self.collection.collectionViewLayout invalidateLayout];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = SCColor.background;
    __weak typeof(self) weakSelf = self;
    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc]
        initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger index, id<NSCollectionLayoutEnvironment> env) {
            BOOL shelf = index == 1 && weakSelf.groups[index].count;
            CGFloat height = index == 0 ? 370.0 : (shelf ? 196.0 : 68.0);
            NSCollectionLayoutDimension *full = [NSCollectionLayoutDimension fractionalWidthDimension:1];
            NSCollectionLayoutSize *size = [NSCollectionLayoutSize
                sizeWithWidthDimension:shelf ? [NSCollectionLayoutDimension absoluteDimension:140] : full
                       heightDimension:[NSCollectionLayoutDimension absoluteDimension:height]];
            NSCollectionLayoutItem *item = [NSCollectionLayoutItem
                itemWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:full
                                                                  heightDimension:[NSCollectionLayoutDimension
                                                                                      fractionalHeightDimension:1]]];
            NSCollectionLayoutSection *section = [NSCollectionLayoutSection
                sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:size subitems:@[ item ]]];
            if (index) {
                section.contentInsets =
                    NSDirectionalEdgeInsetsMake(0, SCPageHorizontalMargin, SCSpacingMD, SCPageHorizontalMargin);
                section.boundarySupplementaryItems = @[ [NSCollectionLayoutBoundarySupplementaryItem
                    boundarySupplementaryItemWithLayoutSize:[NSCollectionLayoutSize
                                                                sizeWithWidthDimension:full
                                                                       heightDimension:[NSCollectionLayoutDimension
                                                                                           absoluteDimension:52]]
                                                elementKind:UICollectionElementKindSectionHeader
                                                  alignment:NSRectAlignmentTop] ];
            }
            if (shelf) {
                section.orthogonalScrollingBehavior =
                    UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuousGroupLeadingBoundary;
                section.interGroupSpacing = 14;
            }
            return section;
        }];

    self.collection = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.collection.backgroundColor = UIColor.clearColor;
    self.collection.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.collection.contentInset = UIEdgeInsetsMake(0, 0, SCSpacingXL, 0);
    self.collection.showsVerticalScrollIndicator = NO;
    self.collection.delegate = self;
    self.collection.dataSource = self;
    for (Class c in @[ SCProfileHeader.class, SCMusicItemCell.class, UICollectionViewCell.class ]) {
        [self.collection registerClass:c forCellWithReuseIdentifier:NSStringFromClass(c)];
    }
    [self.collection registerClass:SCHomeSectionHeaderView.class
        forSupplementaryViewOfKind:UICollectionElementKindSectionHeader
               withReuseIdentifier:@"heading"];
    [self addSubview:self.collection];

    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark];
    self.barBlur = [[UIVisualEffectView alloc] initWithEffect:blur];
    self.barBlur.userInteractionEnabled = NO;
    self.barBlur.alpha = 0.0;
    [self addSubview:self.barBlur];

    self.barDivider = [UIView new];
    self.barDivider.backgroundColor = SCColor.hairline;
    self.barDivider.userInteractionEnabled = NO;
    self.barDivider.alpha = 0.0;
    [self addSubview:self.barDivider];

    self.back = [SCIcon glassCircleButtonWithSymbol:@"chevron.backward" pointSize:16 accessibilityLabel:@"Back"];
    [self.back addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.back];

    self.navName = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:16 weight:UIFontWeightSemibold]
                                         color:SCColor.textPrimary
                                         lines:1];
    self.navName.textAlignment = NSTextAlignmentCenter;
    self.navName.alpha = 0.0;
    [self addSubview:self.navName];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.back mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft).offset(SCPageHorizontalMargin);
        make.top.equalTo(self.mas_safeAreaLayoutGuideTop).offset(6);
        make.size.mas_equalTo(CGSizeMake(36, 36));
    }];
    [self.barBlur mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.leading.trailing.equalTo(self);
        make.bottom.equalTo(self.back).offset(8);
    }];
    [self.barDivider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.bottom.equalTo(self.barBlur);
        make.height.mas_equalTo(0.5);
    }];
    [self.navName mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerY.equalTo(self.back);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft).offset(64);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight).offset(-64);
    }];
    [self.collection mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight);
        make.bottom.equalTo(self.mas_safeAreaLayoutGuideBottom);
    }];
}

#pragma mark - Actions

- (void)tapped:(UIButton *)button {
    if (self.action) {
        self.action(button.tag, button);
    }
}

#pragma mark - Delegate / DataSource

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)view {
    return self.groups.count;
}

- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section {
    return MAX(1, self.groups[section].count);
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    if (!path.section) {
        SCProfileHeader *header = [view dequeueReusableCellWithReuseIdentifier:NSStringFromClass(SCProfileHeader.class)
                                                                  forIndexPath:path];
        [header showFollowingCount:self.groups[3].count];
        NSArray *buttons = @[ header.editButton, header.shareButton, header.moreButton ];
        for (NSUInteger i = 0; i < buttons.count; i++) {
            UIButton *button = buttons[i];
            button.tag = i + 1;
            [button removeTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
            [button addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
        }
        return header;
    }
    NSArray *items = self.groups[path.section];
    if (items.count) {
        SCMusicItemCell *cell = [view dequeueReusableCellWithReuseIdentifier:NSStringFromClass(SCMusicItemCell.class)
                                                                forIndexPath:path];
        cell.moreAction = self.itemOptions;
        [cell showItem:items[path.item]
                detail:path.section == 1 ? @"Recently played" : @"Following"
                  grid:path.section == 1];
        return cell;
    }
    UICollectionViewCell *cell =
        [view dequeueReusableCellWithReuseIdentifier:NSStringFromClass(UICollectionViewCell.class) forIndexPath:path];
    UIListContentConfiguration *content = [UIListContentConfiguration cellConfiguration];
    content.text = (@[
        @"",
        @"No listening history yet.",
        @"Public playlists are unavailable for guests.",
        @"Artists you follow will appear here."
    ])[path.section];
    content.textProperties.color = SCColor.textSecondary;
    content.textProperties.font = SCTypography.body;
    cell.contentConfiguration = content;
    UIBackgroundConfiguration *bg = [UIBackgroundConfiguration clearConfiguration];
    bg.backgroundColor = SCColor.surface;
    bg.cornerRadius = SCCornerRadiusLG;
    bg.strokeColor = SCColor.hairline;
    bg.strokeWidth = 0.5;
    cell.backgroundConfiguration = bg;
    return cell;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)view
           viewForSupplementaryElementOfKind:(NSString *)kind
                                 atIndexPath:(NSIndexPath *)path {
    SCHomeSectionHeaderView *header = [view dequeueReusableSupplementaryViewOfKind:kind
                                                               withReuseIdentifier:@"heading"
                                                                      forIndexPath:path];
    [header configureTitle:(@[ @"", @"Recently played artists", @"Public playlists", @"Following" ])[path.section]];
    return header;
}

- (void)collectionView:(UICollectionView *)view didSelectItemAtIndexPath:(NSIndexPath *)path {
    NSArray *items = self.groups[path.section];
    if (items.count && self.openItem) {
        self.openItem(items[path.item]);
    }
}

- (void)scrollViewDidScroll:(UIScrollView *)view {
    CGFloat progress = MIN(1.0, MAX(0.0, (view.contentOffset.y - 120.0) / 110.0));
    self.navName.alpha = progress;
    self.barBlur.alpha = progress;
    self.barDivider.alpha = progress;
}

@end
