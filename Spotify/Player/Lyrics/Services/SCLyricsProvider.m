#import "SCLyricsProvider.h"
#import "SCLRCParser.h"
#import "SCNeteaseMusicService.h"

@implementation SCLyricsProvider

#pragma mark - Public Methods

+ (void)loadTrack:(SCPlaybackTrack *)track completion:(void (^)(SCLyricsModel *))completion {
    NSString *identifier = track.identifier.copy, *title = track.title.copy,
             *artist = track.artistName ?: track.subtitle;
    [[SCNeteaseMusicService new] fetchLyrics:identifier
                                  completion:^(NSString *lyrics, NSString *translation, NSError *error) {
                                      // 只复用既有 LRC 解析器；没有真实歌词时返回 unavailable，不读取 bundle 模拟歌词。
                                      dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                                          SCLyricsModel *model = [SCLRCParser parse:error ? nil : lyrics
                                                                        translation:error ? nil : translation];
                                          model.trackID = identifier;
                                          model.songName = title;
                                          model.artistName = artist;
                                          dispatch_async(dispatch_get_main_queue(), ^{
                                              completion(model);
                                          });
                                      });
                                  }];
}
@end
