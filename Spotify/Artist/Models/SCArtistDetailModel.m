#import "SCArtistDetailModel.h"
@implementation SCArtistDetailModel

#pragma mark - Lifecycle

- (instancetype)initWithArtist:(SCArtist *)artist
                        tracks:(NSArray<SCTrack *> *)tracks
                        albums:(NSArray<SCAlbum *> *)releases {
    if ((self = [super init])) {
        _artist = artist;
        _popular = tracks.copy;
        _releases = releases.copy;
        _related = @[];
        NSMutableArray *albums = [NSMutableArray new], *singles = [NSMutableArray new];
        for (SCAlbum *album in releases) {
            if ([album.releaseType isEqual:@"Single"] || [album.releaseType isEqual:@"EP"])
                [singles addObject:album];
            else
                [albums addObject:album];
        }
        _albums = albums.copy;
        _singles = singles.copy;
        NSMutableArray *facts = [NSMutableArray new];
        if (artist.musicCount)
            [facts addObject:[NSString stringWithFormat:@"%@ songs", artist.musicCount]];
        if (artist.albumCount)
            [facts addObject:[NSString stringWithFormat:@"%@ albums", artist.albumCount]];
        NSString *bio = artist.biography.length ? artist.biography : @"No biography available.";
        _about = facts.count ? [[facts componentsJoinedByString:@" · "] stringByAppendingFormat:@"\n%@", bio] : bio;
    }
    return self;
}
@end
