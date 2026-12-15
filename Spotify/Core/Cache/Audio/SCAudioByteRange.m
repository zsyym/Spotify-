#import "SCAudioByteRange.h"

@implementation SCAudioByteRange

#pragma mark - Lifecycle

+ (instancetype)rangeFrom:(int64_t)start length:(int64_t)length {
    if (start < 0 || length <= 0 || start > INT64_MAX - length)
        return nil;
    return [[self alloc] initWithStart:start end:start + length];
}

- (instancetype)initWithStart:(int64_t)start end:(int64_t)end {
    if ((self = [super init])) {
        _start = start;
        _end = end;
    }
    return self;
}

#pragma mark - Public Methods

- (SCAudioByteRange *)intersection:(SCAudioByteRange *)other {
    int64_t start = MAX(self.start, other.start);
    return [SCAudioByteRange rangeFrom:start length:MIN(self.end, other.end) - start];
}

- (NSString *)rangeHeader {
    return [NSString stringWithFormat:@"bytes=%lld-%lld", self.start, self.end - 1];
}

#pragma mark - Getters

- (int64_t)length {
    return self.end - self.start;
}
@end

@implementation SCAudioRangeSet

#pragma mark - Lifecycle

- (instancetype)init {
    if ((self = [super init]))
        _ranges = @[];
    return self;
}

#pragma mark - Public Methods

- (void)addRange:(SCAudioByteRange *)range {
    NSMutableArray *result = [NSMutableArray new];
    int64_t start = range.start, end = range.end;
    BOOL inserted = NO;
    for (SCAudioByteRange *existing in self.ranges) {
        if (existing.end < start)
            [result addObject:existing];
        else if (existing.start > end) {
            if (!inserted)
                [result addObject:[SCAudioByteRange rangeFrom:start length:end - start]];
            inserted = YES;
            [result addObject:existing];
        } else {
            start = MIN(start, existing.start);
            end = MAX(end, existing.end);
        }
    }
    if (!inserted)
        [result addObject:[SCAudioByteRange rangeFrom:start length:end - start]];
    _ranges = result.copy;
}

- (NSArray<SCAudioByteRange *> *)missingInRange:(SCAudioByteRange *)range {
    NSMutableArray *missing = [NSMutableArray new];
    int64_t cursor = range.start;
    for (SCAudioByteRange *existing in self.ranges) {
        if (existing.start >= range.end)
            break;
        if (cursor < existing.start)
            [missing addObject:[SCAudioByteRange rangeFrom:cursor length:existing.start - cursor]];
        cursor = MAX(cursor, existing.end);
        if (cursor >= range.end)
            break;
    }
    if (cursor < range.end)
        [missing addObject:[SCAudioByteRange rangeFrom:cursor length:range.end - cursor]];
    return missing.copy;
}

@end
