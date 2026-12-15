#import <UIKit/UIKit.h>
#import "SCAlbum.h"
#import "SCPlaylist.h"
#import "SCNumberedTrackCell.h"
#import "SCPlaybackSnapshot.h"
#import "SCReleaseControlsCell.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SCDetailSectionKind) {
    SCDetailHero,
    SCDetailControls,
    SCDetailTracks,
    SCDetailReleases,
    SCDetailShelf,
    SCDetailNote
};

@interface SCDetailSection : NSObject

@property (nonatomic, assign, readonly) SCDetailSectionKind kind;
@property (nonatomic, copy, readonly, nullable) NSString *heading;
@property (nonatomic, copy, readonly) NSArray<id<SCMusicItem>> *items;

+ (instancetype)section:(SCDetailSectionKind)kind
                  title:(nullable NSString *)heading
                  items:(NSArray<id<SCMusicItem>> *)items;

@end

@interface SCCatalogDetailView : UIView

@property (nonatomic, strong, readonly) UICollectionView *collection;
@property (nonatomic, strong, readonly) UIButton *back;
@property (nonatomic, assign, readonly) CGFloat heroTopInset;
@property (nonatomic, copy, nullable) void (^selectItem)(id<SCMusicItem> item, NSUInteger index);
@property (nonatomic, copy, nullable) void (^moreAction)(id<SCMusicItem> item);
@property (nonatomic, copy, nullable) void (^controlsReady)(SCReleaseControlsCell *cell);
@property (nonatomic, copy, nullable) NSString *note;

@property (nonatomic, strong, readonly) UIButton *statusButton;
- (void)showStatus:(nullable NSString *)title loading:(BOOL)loading actionable:(BOOL)actionable;

- (void)displayItem:(id<SCMusicItem>)item sections:(NSArray<SCDetailSection *> *)sections;
- (void)refreshWithSnapshot:(SCPlaybackSnapshot *)snapshot
                      saved:(BOOL)saved
              playingSource:(BOOL)playingSource
                  hasTracks:(BOOL)hasTracks;
- (void)updateAmbientColorFromImage:(nullable UIImage *)image cacheKey:(nullable NSString *)cacheKey;

// Subclass hooks for the two distinct hero designs.
- (Class)heroClass;
- (void)configureHero:(UICollectionViewCell *)cell;

@end

NS_ASSUME_NONNULL_END
