#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, SCLyricsKind) {
    SCLyricsUnavailable,
    SCLyricsTimed,
    SCLyricsPlain,
    SCLyricsInvalid,
    SCLyricsInstrumental,
    SCLyricsRequestFailed
};
FOUNDATION_EXPORT NSInteger const SCLyricsParserVersion;
FOUNDATION_EXPORT int64_t const SCLyricsUnknownEnd;
FOUNDATION_EXPORT BOOL SCLyricsMilliseconds(NSTimeInterval seconds, int64_t *result);

@interface SCLyricWord : NSObject <NSCopying>
@property (nonatomic, readonly) int64_t startTimeMs, durationMs;
@property (nonatomic, copy, readonly) NSString *text;
@property (nonatomic, readonly) NSRange textRange;
- (instancetype)initWithStart:(int64_t)start duration:(int64_t)duration text:(NSString *)text range:(NSRange)range;
@end

@interface SCLyricLine : NSObject <NSCopying>
@property (nonatomic, readonly) int64_t startTimeMs, endTimeMs;
@property (nonatomic, readonly) NSTimeInterval startTime;  // 旧界面边界适配；内部统一整数毫秒。
@property (nonatomic, copy, readonly) NSString *text;
@property (nonatomic, copy, readonly, nullable) NSString *translatedText, *romanization;
@property (nonatomic, copy, readonly) NSArray<SCLyricWord *> *words;
- (instancetype)initWithStart:(int64_t)start
                          end:(int64_t)end
                         text:(NSString *)text
                  translation:(nullable NSString *)translation
                 romanization:(nullable NSString *)romanization
                        words:(NSArray<SCLyricWord *> *)words;
@end

@interface SCLyricsModel : NSObject <NSCopying>
@property (nonatomic, copy, readonly) NSString *trackID, *songName, *artistName, *sourceIdentifier;
@property (nonatomic, readonly) SCLyricsKind kind;
@property (nonatomic, copy, readonly) NSString *statusMessage;
@property (nonatomic, copy, readonly) NSDictionary<NSString *, NSString *> *metadata;
@property (nonatomic, copy, readonly) NSArray<SCLyricLine *> *lines;
@property (nonatomic, readonly) BOOL hasTranslation, hasRomanization, hasWords;
@property (nonatomic, readonly) int64_t offsetMs;
@property (nonatomic, readonly) NSUInteger estimatedCost;
@property (nonatomic, copy, readonly) NSString *cacheKey;
- (instancetype)initWithTrackID:(NSString *)trackID
                          title:(NSString *)title
                         artist:(NSString *)artist
                         source:(NSString *)source
                           kind:(SCLyricsKind)kind
                       metadata:(NSDictionary *)metadata
                          lines:(NSArray<SCLyricLine *> *)lines;
@end
NS_ASSUME_NONNULL_END
