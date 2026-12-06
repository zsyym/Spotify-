#import "SCLyricsTimeline.h"
@interface SCLyricsTimeline ()
@property (nonatomic, copy) NSArray<SCLyricLine *> *lines;
@property (nonatomic, readwrite) NSInteger cursor;
@property (nonatomic, readwrite) NSUInteger binarySearches, cursorHits;
@end
@implementation SCLyricsTimeline

#pragma mark - Lifecycle

- (instancetype)initWithLines:(NSArray<SCLyricLine *> *)lines {
    if ((self = [super init])) {
        _lines = lines.copy;
        _cursor = NSNotFound;
    }
    return self;
}

#pragma mark - Public Methods

- (void)reset {
    self.cursor = NSNotFound;
}

- (NSInteger)indexAtTimeMs:(int64_t)time durationMs:(int64_t)duration {
    if ([self contains:self.cursor time:time duration:duration]) {
        self.cursorHits++;
        return self.cursor;
    }
    if (self.cursor != NSNotFound && [self contains:self.cursor + 1 time:time duration:duration]) {
        self.cursor++;
        self.cursorHits++;
        return self.cursor;
    }
    self.binarySearches++;
    NSInteger index = [SCLyricsTimeline indexInLines:self.lines atTimeMs:time];
    self.cursor = [self contains:index time:time duration:duration] ? index : NSNotFound;
    return self.cursor;
}

+ (NSInteger)indexInLines:(NSArray<SCLyricLine *> *)lines atTime:(NSTimeInterval)time {
    int64_t ms;
    return SCLyricsMilliseconds(time, &ms) ? [self indexInLines:lines atTimeMs:ms] : NSNotFound;
}

+ (NSInteger)indexInLines:(NSArray<SCLyricLine *> *)lines atTimeMs:(int64_t)time {
    if (time < 0)
        return NSNotFound;
    NSUInteger low = 0, high = lines.count;
    while (low < high) {
        NSUInteger middle = low + (high - low) / 2;
        if (lines[middle].startTimeMs <= time)
            low = middle + 1;
        else
            high = middle;
    }
    if (!low)
        return NSNotFound;
    SCLyricLine *line = lines[low - 1];
    return line.text.length && (line.endTimeMs < 0 || time < line.endTimeMs) ? (NSInteger)low - 1 : NSNotFound;
}

+ (NSInteger)wordIndexInLine:(SCLyricLine *)line timeMs:(int64_t)time {
    NSUInteger low = 0, high = line.words.count;
    while (low < high) {
        NSUInteger mid = low + (high - low) / 2;
        if (line.words[mid].startTimeMs <= time)
            low = mid + 1;
        else
            high = mid;
    }
    return low ? (NSInteger)low - 1 : NSNotFound;  // 空隙保留上一词已完成状态，下一词仍保持未高亮。
}

+ (double)wordProgress:(SCLyricWord *)word timeMs:(int64_t)time {
    if (time < word.startTimeMs)
        return 0;
    if (word.durationMs <= 0)
        return 1;
    return MAX(0, MIN(1, (double)(((long double)time - word.startTimeMs) / word.durationMs)));
}

#pragma mark - Private Methods

- (BOOL)contains:(NSInteger)index time:(int64_t)time duration:(int64_t)duration {
    if (index == NSNotFound || index < 0 || index >= (NSInteger)self.lines.count)
        return NO;
    SCLyricLine *line = self.lines[index];
    int64_t end = line.endTimeMs < 0 ? duration : line.endTimeMs;
    if (duration >= 0 && end >= 0)
        end = MIN(end, duration);
    return line.text.length && time >= line.startTimeMs && (end < 0 || time < end);
}

@end
