#import "SCAccountClient.h"
#import "SCTrack.h"

@interface SCLibrarySync : NSObject
@property (class, nonatomic, readonly) SCLibrarySync *shared;
@property (nonatomic, copy, readonly) NSArray<NSDictionary *> *playlists;
@property (nonatomic, copy, readonly) NSString *syncError;

- (void)start;
- (void)stop;
- (void)refresh;
- (void)writePlaylist:(NSDictionary *)operation completion:(SCAccountCompletion)completion;
- (void)resolveTrackResources:(NSArray<NSString *> *)resources
                   completion:(void (^)(NSDictionary<NSString *, NSString *> *titles))completion;
- (void)loadPlaylist:(NSString *)identifier completion:(SCAccountCompletion)completion;
@end
