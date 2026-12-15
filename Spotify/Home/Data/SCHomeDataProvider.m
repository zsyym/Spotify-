#import "SCHomeDataProvider.h"
#import "SCPlaylist.h"

@implementation SCHomeDataProvider

#pragma mark - Public Methods

+ (NSArray<SCHomeSectionModel *> *)sectionsWithRecommendedPlaylists:(NSArray<SCPlaylist *> *)playlists {
    return @[ [[SCHomeSectionModel alloc] initWithTitle:@"Public Recommendations"
                                                   kind:SCHomeSectionKindPlaylists
                                                  items:playlists] ];
}
@end
