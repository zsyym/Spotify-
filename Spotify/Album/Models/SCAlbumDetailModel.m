#import "SCAlbumDetailModel.h"

@implementation SCAlbumDetailModel

#pragma mark - Lifecycle

- (instancetype)initWithAlbum:(SCAlbum *)album {
    if ((self = [super init])) {
        _album = album;
        NSMutableArray *release = [NSMutableArray new];
        if (album.releaseType.length)
            [release addObject:album.releaseType];
        if (album.publishTime.doubleValue > 0) {
            NSDateFormatter *formatter = [NSDateFormatter new];
            formatter.dateFormat = @"yyyy-MM-dd";
            formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
            formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
            [release addObject:[formatter
                                   stringFromDate:[NSDate dateWithTimeIntervalSince1970:album.publishTime.doubleValue /
                                                                                        1000.0]]];
        }
        _releaseInfo = release.count ? [release componentsJoinedByString:@" · "] : @"Release details unavailable";
        NSTimeInterval total = 0;
        for (SCTrack *track in album.tracks)
            total += MAX(0, track.duration);
        NSString *count =
            album.trackCount
                ? [NSString
                      stringWithFormat:@"%@ songs · %lu loaded", album.trackCount, (unsigned long)album.tracks.count]
                : [NSString stringWithFormat:@"%lu songs loaded", (unsigned long)album.tracks.count];
        if (total > 0)
            count = [count stringByAppendingFormat:@" · %lu min", (unsigned long)(total / 60)];
        _summary =
            album.albumDescription.length ? [count stringByAppendingFormat:@"\n%@", album.albumDescription] : count;
    }
    return self;
}

@end
