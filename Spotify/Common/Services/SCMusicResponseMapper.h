#import "SCAlbum.h"
#import "SCPlaylist.h"
NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT BOOL SCValidID(id _Nullable value);
FOUNDATION_EXPORT BOOL SCValidIdentifier(NSString *identifier);
FOUNDATION_EXPORT NSURL *_Nullable SCArtworkURL(id _Nullable raw);
FOUNDATION_EXPORT NSArray<SCTrack *> *_Nullable SCMapTracks(id _Nullable rows);
FOUNDATION_EXPORT SCPlaylist *_Nullable SCMapPlaylist(id _Nullable row);
FOUNDATION_EXPORT SCAlbum *_Nullable SCMapAlbum(id _Nullable row);
FOUNDATION_EXPORT SCArtist *_Nullable SCMapArtist(id _Nullable row);
NS_ASSUME_NONNULL_END
