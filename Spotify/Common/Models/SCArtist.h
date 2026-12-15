#import "SCMusicItem.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCArtist : NSObject <SCMusicItem>

@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSArray<NSString *> *relatedArtistIDs;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *biography;
@property (nonatomic, copy, nullable) NSURL *backgroundURL;
@property (nonatomic, copy, nullable) NSNumber *musicCount, *albumCount;
@property (nonatomic, copy) NSString *artworkName;
@property (nonatomic, copy, nullable) NSURL *artworkURL;

@end

NS_ASSUME_NONNULL_END
