#import "SCLibraryItemModel.h"
#import "SCAlbum.h"
#import "SCPlaylist.h"

FOUNDATION_EXPORT NSNotificationName const SCLibraryDidChange;
@interface SCLibraryStore : NSObject
@property (class, nonatomic, readonly) SCLibraryStore *sharedStore;
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
- (BOOL)containsItem:(id<SCMusicItem>)item;
- (BOOL)containsKind:(NSString *)kind identifier:(NSString *)identifier;
- (void)setSaved:(BOOL)saved item:(id<SCMusicItem>)item;
- (void)recordPlayedItem:(id<SCMusicItem>)item;
- (NSArray<id<SCMusicItem>> *)recentItemsForKind:(NSString *)kind;
- (NSArray<SCLibraryItemModel *> *)itemsForFilter:(NSString *)filter query:(NSString *)query sort:(NSString *)sort;
// 旧 API 仅用于兼容已有调用；新业务必须携带实体类型和真实模型。
- (BOOL)containsID:(NSString *)identifier;
- (void)setSaved:(BOOL)saved identifier:(NSString *)identifier;
- (void)recordPlayedIDs:(NSArray<NSString *> *)identifiers;
@end
