#import "SCNeteaseMusicService.h"
#import "SCAlbum.h"
NS_ASSUME_NONNULL_BEGIN
// 主线程所有者；三个歌手请求分别交付，失败不会覆盖已成功的数据。
@interface SCCatalogDetailProvider : NSObject
@property (nonatomic, strong, readonly) id<SCMusicItem> item;
@property (nonatomic, copy, readonly) NSArray<SCTrack *> *tracks;
@property (nonatomic, copy, readonly) NSArray<SCAlbum *> *albums;
@property (nonatomic, readonly) BOOL loading, hasMoreAlbums;
@property (nonatomic, strong, readonly, nullable) NSError *error;
@property (nonatomic, copy, nullable) dispatch_block_t didChange;
- (instancetype)initWithItem:(id<SCMusicItem>)item service:(id<SCMusicCatalogProviding>)service;
- (void)refresh;
- (void)loadMoreAlbums;
- (void)cancel;
@end
NS_ASSUME_NONNULL_END
