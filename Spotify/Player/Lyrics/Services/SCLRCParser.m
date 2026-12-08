#import "SCLRCParser.h"

static NSRegularExpression *SCStamp, *SCTag, *SCWordHeader, *SCWordStamp;
static void SCPreparePatterns(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SCStamp =
            [NSRegularExpression regularExpressionWithPattern:@"^\\[([0-9]{1,7}):([0-5][0-9])(?:\\.([0-9]{1,3}))?\\]"
                                                      options:0
                                                        error:nil];
        SCTag = [NSRegularExpression regularExpressionWithPattern:@"^\\[([a-zA-Z]+):([^\\]]*)\\]" options:0 error:nil];
        SCWordHeader = [NSRegularExpression regularExpressionWithPattern:@"^\\[([0-9]{1,10}),([0-9]{1,8})\\]"
                                                                 options:0
                                                                   error:nil];
        SCWordStamp = [NSRegularExpression regularExpressionWithPattern:@"\\(([0-9]{1,10}),([0-9]{1,8}),([0-9]+)\\)"
                                                                options:0
                                                                  error:nil];
    });
}
static NSString *SCString(id value) {
    return [value isKindOfClass:NSString.class] ? value : @"";
}
static NSString *SCTrim(NSString *value) {
    return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

@implementation SCLRCParser

#pragma mark - Public Methods

+ (SCLyricsModel *)parse:(NSString *)source translation:(NSString *)translation {
    return [self parsePayload:@{@"lrc" : source ?: @"", @"tlyric" : translation ?: @""}
                      trackID:@""
                        title:@""
                       artist:@""
                       source:@"lrc"];
}

+ (SCLyricsModel *)parsePayload:(NSDictionary *)payload
                        trackID:(NSString *)trackID
                          title:(NSString *)title
                         artist:(NSString *)artist
                         source:(NSString *)source {
    SCPreparePatterns();
    NSMutableDictionary *metadata = [NSMutableDictionary new];
    BOOL malformed = NO;
    NSArray *base = [self lrcRows:SCString(payload[@"lrc"]) metadata:metadata malformed:&malformed];
    NSArray *wordRows = [self wordRows:SCString(payload[@"yrc"])];
    BOOL words = wordRows.count > 0;
    metadata[@"format"] = words ? @"yrc" : @"lrc";
    if (words && metadata[@"offset"]) {
        metadata[@"lrcOffset"] = metadata[@"offset"];
        metadata[@"offset"] = @"0";  // YRC 为独立的绝对毫秒轴，不能二次套用 LRC 标签。
    }
    NSArray *rows = words ? wordRows : base;
    if (SCString(payload[@"yrc"]).length && !words) {
        metadata[@"wordFallback"] = @"invalid-or-empty-yrc";
        if (!base.count)
            malformed = YES;
    }
    NSMutableDictionary *ignored = [NSMutableDictionary new];
    BOOL ignoredError = NO;
    NSArray *translations =
        [self lrcRows:SCString(payload[words && SCString(payload[@"ytlrc"]).length ? @"ytlrc" : @"tlyric"])
             metadata:ignored
            malformed:&ignoredError];
    [ignored removeAllObjects];
    NSArray *romanizations =
        [self lrcRows:SCString(payload[words && SCString(payload[@"yromalrc"]).length ? @"yromalrc" : @"romalrc"])
             metadata:ignored
            malformed:&ignoredError];
    NSDictionary *translationMap = [self matchRows:rows auxiliary:translations];
    NSDictionary *romanMap = [self matchRows:rows auxiliary:romanizations];
    NSMutableArray *lines = [NSMutableArray new];
    BOOL timed = rows.count && rows[0][@"time"] != nil;
    for (NSUInteger i = 0; i < rows.count; i++) {
        NSDictionary *row = rows[i];
        int64_t start = [row[@"time"] longLongValue];
        int64_t end = row[@"end"]
                          ? [row[@"end"] longLongValue]
                          : (timed && i + 1 < rows.count ? [rows[i + 1][@"time"] longLongValue] : SCLyricsUnknownEnd);
        SCLyricLine *line = [[SCLyricLine alloc] initWithStart:start
                                                           end:end
                                                          text:row[@"text"]
                                                   translation:translationMap[@(i)]
                                                  romanization:romanMap[@(i)]
                                                         words:row[@"words"] ?: @[]];
        [lines addObject:line];
    }
    SCLyricsKind kind =
        timed ? SCLyricsTimed : (lines.count ? SCLyricsPlain : (malformed ? SCLyricsInvalid : SCLyricsUnavailable));
    if ([payload[@"uncollected"] boolValue]) {
        kind = SCLyricsUnavailable;
        [lines removeAllObjects];
    }
    if ([payload[@"nolyric"] boolValue] ||
        (lines.count == 1 && [lines[0] text] &&
         [@[ @"纯音乐，请欣赏", @"纯音乐，请欣赏。" ] containsObject:[lines[0] text]])) {
        kind = SCLyricsInstrumental;
        [lines removeAllObjects];
    }
    return [[SCLyricsModel alloc] initWithTrackID:trackID title:title.length ? title : metadata[@"ti"] ?: @"" artist:artist.length ? artist : metadata[@"ar"] ?: @"" source:source kind:kind metadata:metadata lines:lines];
}

#pragma mark - Private Methods

+ (NSArray *)lrcRows:(NSString *)source metadata:(NSMutableDictionary *)metadata malformed:(BOOL *)malformed {
    if (source.length > 2 * 1024 * 1024) {
        *malformed = YES;
        return @[];
    }
    NSMutableArray *timed = [NSMutableArray new], *plain = [NSMutableArray new];
    __block NSUInteger ordinal = 0;
    [source enumerateLinesUsingBlock:^(NSString *raw, BOOL *stop) {
        if (ordinal >= 20000) {
            *stop = YES;
            *malformed = YES;
            return;
        }
        NSString *line = SCTrim([raw stringByReplacingOccurrencesOfString:@"\uFEFF" withString:@""]);
        if (!line.length)
            return;
        if (line.length > 65536) {
            *malformed = YES;
            return;
        }
        NSMutableArray *times = [NSMutableArray new];
        NSUInteger stamps = 0;
        while ([line hasPrefix:@"["] && stamps++ < 64) {
            NSTextCheckingResult *tag = [SCTag firstMatchInString:line options:0 range:NSMakeRange(0, line.length)];
            if (tag) {
                NSString *key = [[line substringWithRange:[tag rangeAtIndex:1]] lowercaseString];
                metadata[key] = [line substringWithRange:[tag rangeAtIndex:2]];
                line = SCTrim([line substringFromIndex:NSMaxRange(tag.range)]);
                continue;
            }
            NSTextCheckingResult *match = [SCStamp firstMatchInString:line options:0 range:NSMakeRange(0, line.length)];
            if (!match) {
                *malformed = YES;
                return;
            }
            int64_t minute = [[line substringWithRange:[match rangeAtIndex:1]] longLongValue];
            int64_t second = [[line substringWithRange:[match rangeAtIndex:2]] longLongValue];
            NSRange fraction = [match rangeAtIndex:3];
            int64_t ms = fraction.location == NSNotFound
                             ? 0
                             : [[[line substringWithRange:fraction] stringByPaddingToLength:3
                                                                                 withString:@"0"
                                                                            startingAtIndex:0] longLongValue];
            [times addObject:@((minute * 60 + second) * 1000 + ms)];
            line = SCTrim([line substringFromIndex:NSMaxRange(match.range)]);
        }
        if ([line hasPrefix:@"["]) {
            *malformed = YES;
            return;
        }
        if (times.count)
            for (NSNumber *time in times)
                [timed addObject:@{@"time" : time, @"text" : line, @"order" : @(ordinal++)}];
        else if (line.length && ![line hasPrefix:@"{"]) {
            [plain addObject:@{@"text" : line}];
            ordinal++;
        }
    }];
    int64_t offset = 0;
    NSString *offsetText = metadata[@"offset"];
    NSScanner *scanner = [NSScanner scannerWithString:offsetText ?: @""];
    if (![scanner scanLongLong:&offset] || !scanner.isAtEnd || offset > 86400000 || offset < -86400000)
        offset = 0;
    if (offsetText)
        metadata[@"offset"] = [@(offset) stringValue];
    NSMutableArray *shifted = [NSMutableArray new];
    for (NSDictionary *row in timed) {
        NSMutableDictionary *item = [row mutableCopy];
        item[@"time"] = @(MAX(0, [row[@"time"] longLongValue] - offset));
        [shifted addObject:item];
    }
    [shifted sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult result = [a[@"time"] compare:b[@"time"]];
        return result == NSOrderedSame ? [a[@"order"] compare:b[@"order"]] : result;
    }];
    NSMutableArray *grouped = [NSMutableArray new];
    NSMutableSet<NSString *> *groupTexts = [NSMutableSet new];
    for (NSDictionary *row in shifted) {
        NSMutableDictionary *last = grouped.lastObject;
        if ([last[@"time"] isEqual:row[@"time"]]) {
            NSString *text = row[@"text"];
            if (text.length && ![groupTexts containsObject:text])
                last[@"text"] = [last[@"text"] length] ? [last[@"text"] stringByAppendingFormat:@"\n%@", text] : text;
        } else {
            [grouped addObject:[row mutableCopy]];
            [groupTexts removeAllObjects];
        }
        [groupTexts addObject:row[@"text"]];
    }
    return grouped.count ? grouped.copy : plain.copy;
}

+ (NSArray *)wordRows:(NSString *)source {
    if (!source.length || source.length > 2 * 1024 * 1024)
        return @[];
    NSMutableArray *rows = [NSMutableArray new];
    __block BOOL invalid = NO;
    [source enumerateLinesUsingBlock:^(NSString *raw, BOOL *stop) {
        NSString *line = SCTrim(raw);
        if (!line.length || [line hasPrefix:@"{"])
            return;  // 接口的 JSON 元信息行不是歌词。
        if (rows.count >= 20000 || line.length > 65536) {
            invalid = YES;
            *stop = YES;
            return;
        }
        NSTextCheckingResult *header = [SCWordHeader firstMatchInString:line
                                                                options:0
                                                                  range:NSMakeRange(0, line.length)];
        if (!header) {
            invalid = YES;
            *stop = YES;
            return;
        }
        int64_t start = [[line substringWithRange:[header rangeAtIndex:1]] longLongValue],
                duration = [[line substringWithRange:[header rangeAtIndex:2]] longLongValue];
        if (duration <= 0) {
            invalid = YES;
            *stop = YES;
            return;
        }
        NSString *body = [line substringFromIndex:NSMaxRange(header.range)];
        NSArray<NSTextCheckingResult *> *matches = [SCWordStamp matchesInString:body
                                                                        options:0
                                                                          range:NSMakeRange(0, body.length)];
        if (!matches.count || matches[0].range.location != 0) {
            invalid = YES;
            *stop = YES;
            return;
        }
        NSMutableArray *words = [NSMutableArray new];
        NSMutableString *text = [NSMutableString new];
        int64_t previousEnd = start;
        for (NSUInteger i = 0; i < matches.count; i++) {
            NSTextCheckingResult *match = matches[i];
            int64_t wordStart = [[body substringWithRange:[match rangeAtIndex:1]] longLongValue],
                    wordDuration = [[body substringWithRange:[match rangeAtIndex:2]] longLongValue];
            NSUInteger begin = NSMaxRange(match.range),
                       end = i + 1 < matches.count ? matches[i + 1].range.location : body.length;
            NSString *wordText = [body substringWithRange:NSMakeRange(begin, end - begin)];
            if (wordStart < previousEnd || wordStart < start || wordStart + wordDuration > start + duration ||
                [wordText containsString:@"("]) {
                invalid = YES;
                *stop = YES;
                return;
            }
            [words addObject:[[SCLyricWord alloc] initWithStart:wordStart
                                                       duration:wordDuration
                                                           text:wordText
                                                          range:NSMakeRange(text.length, wordText.length)]];
            [text appendString:wordText];
            previousEnd = wordStart + wordDuration;
        }
        if (!text.length) {
            invalid = YES;
            *stop = YES;
            return;
        }
        [rows addObject:@{
            @"time" : @(start),
            @"end" : @(start + duration),
            @"text" : text.copy,
            @"words" : words.copy
        }];
    }];
    if (invalid)
        return @[];
    [rows sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"time"] compare:b[@"time"]];
    }];
    for (NSUInteger i = 1; i < rows.count; i++)
        if ([rows[i][@"time"] longLongValue] < [rows[i - 1][@"end"] longLongValue])
            return @[];
    return rows.copy;
}

+ (NSDictionary *)matchRows:(NSArray *)rows auxiliary:(NSArray *)auxiliary {
    if (!rows.count || !auxiliary.count || !rows[0][@"time"] || !auxiliary[0][@"time"])
        return @{};
    NSMutableDictionary *exact = [NSMutableDictionary new], *result = [NSMutableDictionary new];
    NSMutableSet<NSNumber *> *used = [NSMutableSet new];
    for (NSUInteger j = 0; j < auxiliary.count; j++)
        exact[auxiliary[j][@"time"]] = @(j);
    for (NSUInteger i = 0; i < rows.count; i++) {
        NSNumber *index = exact[rows[i][@"time"]];
        if (index) {
            result[@(i)] = auxiliary[index.unsignedIntegerValue][@"text"];
            [used addObject:index];
        }
    }
    NSMutableArray *remaining = [NSMutableArray new];
    for (NSUInteger j = 0; j < auxiliary.count; j++)
        if (![used containsObject:@(j)])
            [remaining addObject:auxiliary[j]];
    NSUInteger cursor = 0;
    for (NSUInteger i = 0; i < rows.count; i++) {
        if (result[@(i)])
            continue;
        int64_t time = [rows[i][@"time"] longLongValue];
        while (cursor < remaining.count && [remaining[cursor][@"time"] longLongValue] < time - 150)
            cursor++;
        if (cursor >= remaining.count)
            break;
        while (cursor + 1 < remaining.count && [remaining[cursor + 1][@"time"] longLongValue] <= time)
            cursor++;
        NSUInteger candidate = cursor;
        if (cursor + 1 < remaining.count && llabs([remaining[cursor + 1][@"time"] longLongValue] - time) <
                                                llabs([remaining[cursor][@"time"] longLongValue] - time))
            candidate++;
        if (llabs([remaining[candidate][@"time"] longLongValue] - time) <= 150) {
            result[@(i)] = remaining[candidate][@"text"];
            cursor = candidate + 1;
        }
    }
    return result.copy;
}

@end
