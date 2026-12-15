#import "SCLyricsModel.h"

NSInteger const SCLyricsParserVersion = 2;
int64_t const SCLyricsUnknownEnd = -1;
BOOL SCLyricsMilliseconds(NSTimeInterval seconds, int64_t *result) {
    if (!isfinite(seconds) || seconds < 0 || seconds > (double)INT64_MAX / 1000.0 - 1)
        return NO;
    if (result)
        *result = (int64_t)llround(seconds * 1000);
    return YES;
}
@implementation SCLyricWord

#pragma mark - Lifecycle

+ (BOOL)accessInstanceVariablesDirectly {
    return NO;
}

- (instancetype)initWithStart:(int64_t)start duration:(int64_t)duration text:(NSString *)text range:(NSRange)range {
    if ((self = [super init])) {
        _startTimeMs = start;
        _durationMs = duration;
        _text = [text copy];
        _textRange = range;
    }
    return self;
}

#pragma mark - Public Methods

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

@end
@implementation SCLyricLine

#pragma mark - Lifecycle

+ (BOOL)accessInstanceVariablesDirectly {
    return NO;
}

- (instancetype)initWithStart:(int64_t)start
                          end:(int64_t)end
                         text:(NSString *)text
                  translation:(NSString *)translation
                 romanization:(NSString *)romanization
                        words:(NSArray *)words {
    if ((self = [super init])) {
        _startTimeMs = start;
        _endTimeMs = end;
        _text = [text copy];
        _translatedText = [translation copy];
        _romanization = [romanization copy];
        _words = [[NSArray alloc] initWithArray:words copyItems:YES];
    }
    return self;
}

#pragma mark - Public Methods

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

#pragma mark - Getters

- (NSTimeInterval)startTime {
    return self.startTimeMs / 1000.0;
}

@end
@implementation SCLyricsModel

#pragma mark - Lifecycle

+ (BOOL)accessInstanceVariablesDirectly {
    return NO;
}

- (instancetype)initWithTrackID:(NSString *)trackID
                          title:(NSString *)title
                         artist:(NSString *)artist
                         source:(NSString *)source
                           kind:(SCLyricsKind)kind
                       metadata:(NSDictionary *)metadata
                          lines:(NSArray *)lines {
    if ((self = [super init])) {
        _trackID = [trackID copy];
        _songName = [title copy];
        _artistName = [artist copy];
        _sourceIdentifier = [source copy];
        _kind = kind;
        _metadata = [[NSDictionary alloc] initWithDictionary:metadata copyItems:YES];
        _lines = [[NSArray alloc] initWithArray:lines copyItems:YES];
        _offsetMs = [_metadata[@"offset"] longLongValue];
        _estimatedCost = 256;
        for (SCLyricLine *line in _lines) {
            _hasTranslation |= line.translatedText.length > 0;
            _hasRomanization |= line.romanization.length > 0;
            _hasWords |= line.words.count > 0;
            _estimatedCost += 96 + (line.text.length + line.translatedText.length + line.romanization.length) * 2 +
                              line.words.count * 64;
        }
        _cacheKey =
            [[NSString alloc] initWithFormat:@"%@|%@|yrc-lrc|v%ld", source, trackID, (long)SCLyricsParserVersion];
    }
    return self;
}

#pragma mark - Public Methods

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

#pragma mark - Getters

- (NSString *)statusMessage {
    switch (self.kind) {
        case SCLyricsInstrumental:
            return @"纯音乐，请欣赏";
        case SCLyricsRequestFailed:
            return @"歌词加载失败，请重试";
        case SCLyricsInvalid:
            return @"歌词格式暂不支持";
        case SCLyricsUnavailable:
            return @"暂无歌词";
        case SCLyricsPlain:
            return @"静态歌词";
        case SCLyricsTimed:
            return @"";
    }
}

@end
