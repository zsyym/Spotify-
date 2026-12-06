#import "SCLyricsModel.h"
NS_ASSUME_NONNULL_BEGIN
@interface SCLRCParser : NSObject
+ (SCLyricsModel *)parse:(nullable NSString *)source translation:(nullable NSString *)translation;
+ (SCLyricsModel *)parsePayload:(NSDictionary *)payload
                        trackID:(NSString *)trackID
                          title:(NSString *)title
                         artist:(NSString *)artist
                         source:(NSString *)source;
@end
NS_ASSUME_NONNULL_END
