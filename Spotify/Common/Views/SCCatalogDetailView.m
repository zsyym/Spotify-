#import "SCCatalogDetailView.h"
#import "SCHomeSectionHeaderView.h"
#import "SCMusicItemCell.h"
#import "SCPlayerStyle.h"
#import "SCPlaybackQueueManager.h"

@implementation SCDetailSection

+ (instancetype)section:(SCDetailSectionKind)kind
                  title:(nullable NSString *)heading
                  items:(NSArray<id<SCMusicItem>> *)items {
    SCDetailSection *section = [self new];
    section->_kind = kind;
    section->_heading = heading.copy;
    section->_items = items.copy;
    return section;
}

@end

@interface SCCatalogDetailView () <UICollectionViewDataSource, UICollectionViewDelegate>

@property (nonatomic, copy) NSArray<SCDetailSection *> *sections;
@property (nonatomic, strong) id<SCMusicItem> item;
@property (nonatomic, strong) UIVisualEffectView *barBlur;
@property (nonatomic, strong) UIView *barTint;
@property (nonatomic, strong) UIView *barDivider;
@property (nonatomic, strong) UILabel *navTitle;
@property (nonatomic, strong) UIColor *ambientColor;
@property (nonatomic, assign) NSUInteger ambientToken;
@property (nonatomic, strong) SCPlaybackSnapshot *snapshot;
@property (nonatomic, assign) BOOL saved;
@property (nonatomic, assign) BOOL playingSource;
@property (nonatomic, assign) BOOL hasTracks;

@end

@implementation SCCatalogDetailView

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

- (void)safeAreaInsetsDidChange {
    [super safeAreaInsetsDidChange];
    UICollectionViewCell *hero = [self.collection cellForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    if (hero) {
        [self configureHero:hero];
    }
    [self.collection.collectionViewLayout invalidateLayout];
}

#pragma mark - Public Methods

- (CGFloat)heroTopInset {
    return self.safeAreaInsets.top + 52.0;
}

- (void)displayItem:(id<SCMusicItem>)item sections:(NSArray<SCDetailSection *> *)sections {
    if (![self.item.identifier isEqual:item.identifier] || self.item != item)
        [self updateAmbientColorFromImage:nil cacheKey:nil];
    self.item = item;
    self.sections = sections;
    self.navTitle.text = item.title;
    if ([self isArtist]) {
        [SCGradient applyAmbientGradientToLayer:(CAGradientLayer *)self.layer
                                       topColor:SCColor.background
                                    bottomColor:SCColor.background
                                       animated:NO];
    }
    [self.collection reloadData];
    [self.collection.collectionViewLayout invalidateLayout];
}

- (void)showStatus:(NSString *)title loading:(BOOL)loading actionable:(BOOL)actionable {
    UIEdgeInsets insets = self.collection.contentInset;
    insets.bottom = SCSpacingXL + (title.length ? 48 : 0);
    self.collection.contentInset = insets;
    self.statusButton.hidden = !title.length;
    self.statusButton.enabled = actionable && !loading;
    [self.statusButton setTitle:[NSString stringWithFormat:@"  %@  ", title ?: @""] forState:UIControlStateNormal];
    self.statusButton.accessibilityValue = loading ? @"Loading" : nil;
}

- (Class)heroClass {
    return UICollectionViewCell.class;
}

- (void)configureHero:(UICollectionViewCell *)cell {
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
                                      self.barTint.backgroundColor = [color colorWithAlphaComponent:0.55];
                                      if (![self isArtist]) {
                                          [SCGradient applyThreeStopAmbientGradientToLayer:(CAGradientLayer *)self.layer
                                                                                  topColor:color
                                                                               bottomColor:SCColor.background
                                                                                  animated:YES];
                                      }
                                  }];
}

- (void)refreshWithSnapshot:(SCPlaybackSnapshot *)snapshot
                      saved:(BOOL)saved
              playingSource:(BOOL)playingSource
                  hasTracks:(BOOL)hasTracks {
    self.snapshot = snapshot;
    self.saved = saved;
    self.playingSource = playingSource;
    self.hasTracks = hasTracks;
    for (NSIndexPath *path in self.collection.indexPathsForVisibleItems) {
        UICollectionViewCell *cell = [self.collection cellForItemAtIndexPath:path];
        if ([cell isKindOfClass:SCNumberedTrackCell.class]) {
            [self renderTrack:(SCNumberedTrackCell *)cell path:path];
        } else if ([cell isKindOfClass:SCReleaseControlsCell.class]) {
            [self renderControls:(SCReleaseControlsCell *)cell];
        }
    }
}

#pragma mark - UI Setup

- (void)setupUI {
    [SCGradient applyThreeStopAmbientGradientToLayer:(CAGradientLayer *)self.layer
                                            topColor:self.ambientColor
                                         bottomColor:SCColor.background
                                            animated:NO];

    __weak typeof(self) weakSelf = self;
    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc]
        initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger index, id<NSCollectionLayoutEnvironment> env) {
            return [weakSelf layoutAt:index width:env.container.effectiveContentSize.width];
        }];

    _collection = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.collection.backgroundColor = UIColor.clearColor;
    self.collection.alwaysBounceVertical = YES;
    self.collection.showsVerticalScrollIndicator = NO;
    self.collection.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.collection.contentInset = UIEdgeInsetsMake(0, 0, SCSpacingXL, 0);
    self.collection.dataSource = self;
    self.collection.delegate = self;

    for (Class type in @[
             [self heroClass],
             SCReleaseControlsCell.class,
             SCNumberedTrackCell.class,
             SCMusicItemCell.class,
             UICollectionViewCell.class
         ]) {
        [self.collection registerClass:type forCellWithReuseIdentifier:NSStringFromClass(type)];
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

    self.navTitle = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:16 weight:UIFontWeightSemibold]
                                          color:SCColor.textPrimary
                                          lines:1];
    self.navTitle.textAlignment = NSTextAlignmentCenter;
    self.navTitle.alpha = 0.0;
    self.navTitle.accessibilityTraits |= UIAccessibilityTraitHeader;
    [self addSubview:self.navTitle];

    _back = [SCIcon glassCircleButtonWithSymbol:@"chevron.backward" pointSize:16 accessibilityLabel:@"Back"];
    [self addSubview:self.back];
    _statusButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.statusButton.backgroundColor = SCColor.surface;
    self.statusButton.tintColor = SCColor.primaryGreen;
    self.statusButton.layer.cornerRadius = 16;
    self.statusButton.hidden = YES;
    [self addSubview:self.statusButton];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.statusButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.bottom.equalTo(self.mas_safeAreaLayoutGuideBottom).offset(-8);
        make.centerX.equalTo(self);
        make.leading.greaterThanOrEqualTo(self).offset(16);
        make.trailing.lessThanOrEqualTo(self).offset(-16);
        make.height.mas_equalTo(40);
    }];
    [self.back mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.mas_safeAreaLayoutGuideTop).offset(6);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft).offset(SCPageHorizontalMargin);
        make.size.mas_equalTo(CGSizeMake(36, 36));
    }];
    [self.barBlur mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.leading.trailing.equalTo(self);
        make.bottom.equalTo(self.back).offset(8);
    }];
    [self.barTint mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.barBlur);
    }];
    [self.barDivider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.bottom.equalTo(self.barBlur);
        make.height.mas_equalTo(0.5);
    }];
    [self.navTitle mas_makeConstraints:^(MASConstraintMaker *make) {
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

#pragma mark - Delegate / DataSource

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collection {
    return self.sections.count;
}

- (NSInteger)collectionView:(UICollectionView *)collection numberOfItemsInSection:(NSInteger)section {
    return self.sections[section].items.count;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collection cellForItemAtIndexPath:(NSIndexPath *)path {
    SCDetailSection *section = self.sections[path.section];
    id<SCMusicItem> item = section.items[path.item];
    switch (section.kind) {
        case SCDetailHero: {
            UICollectionViewCell *hero =
                [collection dequeueReusableCellWithReuseIdentifier:NSStringFromClass([self heroClass])
                                                      forIndexPath:path];
            [self configureHero:hero];
            return hero;
        }
        case SCDetailControls: {
            SCReleaseControlsCell *cell =
                [collection dequeueReusableCellWithReuseIdentifier:NSStringFromClass(SCReleaseControlsCell.class)
                                                      forIndexPath:path];
            [self renderControls:cell];
            if (self.controlsReady) {
                self.controlsReady(cell);
            }
            return cell;
        }
        case SCDetailTracks: {
            SCNumberedTrackCell *cell =
                [collection dequeueReusableCellWithReuseIdentifier:NSStringFromClass(SCNumberedTrackCell.class)
                                                      forIndexPath:path];
            [self renderTrack:cell path:path];
            __weak typeof(self) weakSelf = self;
            cell.moreAction = ^(SCTrack *selected) {
                if (weakSelf.moreAction) {
                    weakSelf.moreAction(selected);
                }
            };
            return cell;
        }
        case SCDetailNote: {
            UICollectionViewCell *cell =
                [collection dequeueReusableCellWithReuseIdentifier:NSStringFromClass(UICollectionViewCell.class)
                                                      forIndexPath:path];
            UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
            content.text = self.note;
            content.textProperties.color = SCColor.textSecondary;
            content.textProperties.font = SCTypography.body;
            content.textProperties.numberOfLines = 0;
            content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(14, 14, 14, 14);
            cell.contentConfiguration = content;
            UIBackgroundConfiguration *bg = [UIBackgroundConfiguration clearConfiguration];
            bg.backgroundColor = SCColor.surface;
            bg.cornerRadius = SCCornerRadiusLG;
            bg.strokeColor = SCColor.hairline;
            bg.strokeWidth = 0.5;
            cell.backgroundConfiguration = bg;
            return cell;
        }
        default: {
            SCMusicItemCell *cell =
                [collection dequeueReusableCellWithReuseIdentifier:NSStringFromClass(SCMusicItemCell.class)
                                                      forIndexPath:path];
            NSString *detail = @"Artist";
            if ([(NSObject *)item isKindOfClass:SCAlbum.class]) {
                SCAlbum *album = (SCAlbum *)item;
                detail = album.releaseYear
                             ? [NSString stringWithFormat:@"%@ · %ld", album.releaseType, (long)album.releaseYear]
                             : album.releaseType;
            }
            [cell showItem:item detail:detail grid:section.kind == SCDetailShelf];
            cell.moreAction = self.moreAction;
            return cell;
        }
    }
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)collection
           viewForSupplementaryElementOfKind:(NSString *)kind
                                 atIndexPath:(NSIndexPath *)path {
    SCHomeSectionHeaderView *header = [collection dequeueReusableSupplementaryViewOfKind:kind
                                                                     withReuseIdentifier:@"heading"
                                                                            forIndexPath:path];
    [header configureTitle:self.sections[path.section].heading ?: @""];
    return header;
}

- (void)collectionView:(UICollectionView *)collection didSelectItemAtIndexPath:(NSIndexPath *)path {
    SCDetailSection *section = self.sections[path.section];
    [collection deselectItemAtIndexPath:path animated:NO];
    if ((section.kind == SCDetailShelf || section.kind == SCDetailReleases || section.kind == SCDetailTracks) &&
        self.selectItem) {
        self.selectItem(section.items[path.item], path.item);
    }
}

- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    if (scroll != self.collection) {
        return;
    }
    CGFloat heroHeight = [self.collection.collectionViewLayout
                             layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]]
                             .size.height;
    CGFloat travel =
        MAX(1.0, MIN(heroHeight - self.heroTopInset, scroll.contentSize.height - scroll.bounds.size.height));
    CGFloat progress = scroll.contentOffset.y > 0
                           ? MAX(0.0, MIN(1.0, (scroll.contentOffset.y - travel * 0.48) / MAX(1.0, travel * 0.42)))
                           : 0.0;
    self.barBlur.alpha = progress;
    self.barTint.alpha = progress;
    self.barDivider.alpha = progress;
    self.navTitle.alpha = progress;
    if (![SCAnimation reduceMotionEnabled]) {
        self.navTitle.transform = CGAffineTransformMakeTranslation(0, (1.0 - progress) * 4.0);
    } else {
        self.navTitle.transform = CGAffineTransformIdentity;
    }
}

#pragma mark - Private Methods

- (NSCollectionLayoutSection *)layoutAt:(NSInteger)index width:(CGFloat)width {
    if (index >= (NSInteger)self.sections.count) {
        return nil;
    }
    SCDetailSection *section = self.sections[index];
    BOOL shelf = section.kind == SCDetailShelf;
    CGFloat topSafe = self.safeAreaInsets.top;
    CGFloat height = 64.0;
    switch (section.kind) {
        case SCDetailHero:
            height = [self isArtist] ? MIN(width * 0.88 + topSafe * 0.5, 410.0)
                                     : MIN(width * 0.60, 236.0) + 150.0 + topSafe + 44.0;
            break;
        case SCDetailShelf:
            height = 196.0;
            break;
        case SCDetailNote:
            height = [self isArtist] ? 124.0 : 88.0;
            break;
        case SCDetailControls:
            height = 72.0;
            break;
        default:
            break;
    }
    NSCollectionLayoutDimension *full = [NSCollectionLayoutDimension fractionalWidthDimension:1];
    // 真实简介长度不固定，让系统内容配置自适应高度，避免继续使用模拟文案的固定高度。
    NSCollectionLayoutDimension *rowHeight = section.kind == SCDetailNote
                                                 ? [NSCollectionLayoutDimension estimatedDimension:height]
                                                 : [NSCollectionLayoutDimension absoluteDimension:height];
    NSCollectionLayoutDimension *itemHeight =
        section.kind == SCDetailNote ? rowHeight : [NSCollectionLayoutDimension fractionalHeightDimension:1];
    NSCollectionLayoutSize *size = [NSCollectionLayoutSize
        sizeWithWidthDimension:shelf ? [NSCollectionLayoutDimension absoluteDimension:140] : full
               heightDimension:rowHeight];
    NSCollectionLayoutItem *item = [NSCollectionLayoutItem
        itemWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:full heightDimension:itemHeight]];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:size subitems:@[ item ]];
    NSCollectionLayoutSection *layout = [NSCollectionLayoutSection sectionWithGroup:group];
    CGFloat margin = section.kind == SCDetailHero ? 0.0 : SCSpacingLG;
    CGFloat bottomInset = section.kind == SCDetailNote ? SCSpacingLG : (shelf ? SCSpacingMD : SCSpacingXS);
    layout.contentInsets = NSDirectionalEdgeInsetsMake(0, margin, bottomInset, margin);
    if (shelf) {
        layout.orthogonalScrollingBehavior =
            UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuousGroupLeadingBoundary;
        layout.interGroupSpacing = 14;
    } else if (section.kind == SCDetailTracks) {
        layout.interGroupSpacing = 2;
    }
    if (section.heading.length) {
        NSCollectionLayoutSize *headerSize =
            [NSCollectionLayoutSize sizeWithWidthDimension:full
                                           heightDimension:[NSCollectionLayoutDimension absoluteDimension:52]];
        layout.boundarySupplementaryItems = @[ [NSCollectionLayoutBoundarySupplementaryItem
            boundarySupplementaryItemWithLayoutSize:headerSize
                                        elementKind:UICollectionElementKindSectionHeader
                                          alignment:NSRectAlignmentTop] ];
    }
    return layout;
}

- (BOOL)isArtist {
    return [(NSObject *)self.item isKindOfClass:SCArtist.class];
}

- (void)renderTrack:(SCNumberedTrackCell *)cell path:(NSIndexPath *)path {
    SCTrack *track = (SCTrack *)self.sections[path.section].items[path.item];
    [cell showTrack:track
             number:path.item + 1
            artwork:[self isArtist]
            current:[track.identifier isEqual:self.snapshot.track.identifier]
            playing:self.snapshot.playing];
}

- (void)renderControls:(SCReleaseControlsCell *)cell {
    [cell renderArtist:[self isArtist]
                 saved:self.saved
               playing:self.playingSource
               shuffle:self.snapshot.queueSnapshot.shuffleEnabled
               enabled:self.hasTracks];
}

@end
