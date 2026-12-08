#import "SCMusicItem.h"

typedef NS_ENUM(NSInteger, SCHomeSectionKind) {
    SCHomeSectionKindShortcuts,
    SCHomeSectionKindPlaylists,
    SCHomeSectionKindAlbums,
    SCHomeSectionKindTracks,
    SCHomeSectionKindArtists
};
NS_ASSUME_NONNULL_BEGIN

@interface SCHomeSectionModel : NSObject

@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, readonly) BOOL loading;
@property (nonatomic, strong, readonly, nullable) NSError *error;
@property (nonatomic, assign, readonly) SCHomeSectionKind kind;
@property (nonatomic, copy, readonly) NSArray<id<SCMusicItem>> *items;

- (instancetype)initWithTitle:(NSString *)title kind:(SCHomeSectionKind)kind items:(NSArray<id<SCMusicItem>> *)items;

- (instancetype)initWithTitle:(NSString *)title
                         kind:(SCHomeSectionKind)kind
                        items:(NSArray<id<SCMusicItem>> *)items
                      loading:(BOOL)loading
                        error:(nullable NSError *)error;
@end

NS_ASSUME_NONNULL_END
