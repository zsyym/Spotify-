#import <XCTest/XCTest.h>
#import "SCLRCParser.h"
#import "SCLyricsTimeline.h"

@interface SCLyricsTests : XCTestCase
@end
@implementation SCLyricsTests

- (void)testParsingAndTranslation {
    NSString *source = @"[ti:Blue]\r\n[al:Test]\r\n[ar:Sample]\r\n[offset:+100]\r\n[00:08.125][00:02.50]中文\r\n[00:02."
                       @"50]replacement\r\n[00:61]invalid\r\n[01:05]end";
    SCLyricsModel *m = [SCLRCParser parse:source translation:@"[offset:100]\n[00:08.125]translation\n[00:01]unused"];
    XCTAssertEqual(m.kind, SCLyricsTimed);
    XCTAssertEqual(m.lines.count, 3);
    XCTAssertEqualObjects(m.metadata[@"al"], @"Test");
    XCTAssertEqualObjects(m.songName, @"Blue");
    XCTAssertEqualObjects(m.artistName, @"Sample");
    XCTAssertEqualWithAccuracy(m.lines[0].startTime, 2.4, 0.0001);
    XCTAssertEqualObjects(m.lines[0].text, @"中文\nreplacement");
    XCTAssertNil(m.lines[0].translatedText);
    XCTAssertEqualObjects(m.lines[1].text, @"中文");
    XCTAssertEqualObjects(m.lines[1].translatedText, @"translation");
    XCTAssertEqualWithAccuracy(m.lines[1].startTime, 8.025, 0.00001);
    XCTAssertTrue(m.hasTranslation);
}

- (void)testFallbacks {
    XCTAssertEqual([SCLRCParser parse:@"" translation:nil].kind, SCLyricsUnavailable);
    XCTAssertEqual([SCLRCParser parse:@"[by:writer]\n[ti:Melody]" translation:nil].kind, SCLyricsUnavailable);
    XCTAssertEqual([SCLRCParser parse:@"[00:99]bad\n[00:-5]also bad" translation:nil].kind, SCLyricsInvalid);
    SCLyricsModel *plain = [SCLRCParser parse:@" hello \r\n\r\n你好" translation:nil];
    XCTAssertEqual(plain.kind, SCLyricsPlain);
    XCTAssertEqual(plain.lines.count, 2);
    XCTAssertEqualWithAccuracy(
        [SCLRCParser parse:@"[offset:-500]\n[00:02]a" translation:nil].lines.firstObject.startTime, 2.5, 0.0001);
}

- (void)testRandomAccess {
    NSArray<SCLyricLine *> *lines = [SCLRCParser parse:@"[00:01]one\n[00:03]two" translation:nil].lines;
    NSArray *duplicates = @[ lines[0], lines[0], lines[1] ];
    XCTAssertEqual([SCLyricsTimeline indexInLines:@[] atTime:2], NSNotFound);
    XCTAssertEqual([SCLyricsTimeline indexInLines:lines atTime:0], NSNotFound);
    XCTAssertEqual([SCLyricsTimeline indexInLines:duplicates atTime:1], 1);
    XCTAssertEqual([SCLyricsTimeline indexInLines:lines atTime:40], 1);
    XCTAssertEqual([SCLyricsTimeline indexInLines:lines atTime:2], 0);
    XCTAssertEqual([SCLyricsTimeline indexInLines:lines atTime:3], 1);
}

@end

@interface SCLyricsAlgorithmTests : XCTestCase
@end
@implementation SCLyricsAlgorithmTests

- (SCLyricsModel *)payload:(NSDictionary *)payload {
    return [SCLRCParser parsePayload:payload trackID:@"1" title:@"" artist:@"" source:@"test"];
}

- (void)testTimestampPrecision {
    NSArray<SCLyricLine *> *lines =
        [SCLRCParser parse:@"[01:23]a\n[01:23.4]b\n[01:23.45]c\n[01:23.456]d" translation:nil].lines;
    NSArray *expected = @[ @83000, @83400, @83450, @83456 ];
    XCTAssertEqual(lines.count, expected.count);
    for (NSUInteger i = 0; i < lines.count; i++)
        XCTAssertEqual(lines[i].startTimeMs, [expected[i] longLongValue]);
}

- (void)testBOMUnicodeAndNewlines {
    SCLyricsModel *model = [SCLRCParser
              parse:@"\uFEFF[ti:标题]\r[00:03]👨‍👩‍👧‍👦 café\r\n[00:01]中文\n\n[00:02]English"
        translation:nil];
    XCTAssertEqual(model.lines.count, 3u);
    XCTAssertEqualObjects(model.lines.lastObject.text, @"👨‍👩‍👧‍👦 café");
    XCTAssertEqualObjects(model.songName, @"标题");
}

- (void)testMultipleTagsMixedMetadata {
    SCLyricsModel *model = [SCLRCParser parse:@"[by:Author][ar:Artist][00:02][00:01]repeat" translation:nil];
    XCTAssertEqual(model.lines.count, 2u);
    XCTAssertEqualObjects(model.metadata[@"by"], @"Author");
    XCTAssertEqual(model.lines[0].endTimeMs, 2000);
    XCTAssertEqual(model.lines[1].endTimeMs, SCLyricsUnknownEnd);
}

- (void)testStableDuplicateGrouping {
    SCLyricsModel *model = [SCLRCParser parse:@"[00:02]C\n[00:01]A\n[00:01]B\n[00:01]B" translation:nil];
    XCTAssertEqual(model.lines.count, 2u);
    XCTAssertEqualObjects(model.lines[0].text, @"A\nB");
}

- (void)testOffsetAppliedExactlyOnce {
    SCLyricsModel *model = [SCLRCParser parse:@"[offset:500]\n[00:01]a" translation:@"[offset:500]\n[00:01]译文"];
    XCTAssertEqual(model.lines[0].startTimeMs, 500);
    XCTAssertEqual(model.offsetMs, 500);
    XCTAssertEqualObjects(model.lines[0].translatedText, @"译文");
}

- (void)testNegativeOffsetAndClamping {
    XCTAssertEqual([SCLRCParser parse:@"[offset:-500]\n[00:01]a" translation:nil].lines[0].startTimeMs, 1500);
    XCTAssertEqual([SCLRCParser parse:@"[offset:2000]\n[00:01]a" translation:nil].lines[0].startTimeMs, 0);
    XCTAssertEqual([SCLRCParser parse:@"[offset:bogus]\n[00:01]a" translation:nil].lines[0].startTimeMs, 1000);
}

- (void)testInvalidLinesDoNotDiscardValidLines {
    SCLyricsModel *model = [SCLRCParser parse:@"[00:60]bad\n[00:1]bad\n[00:01.1234]bad\n[00:02\n[00:03]good"
                                  translation:nil];
    XCTAssertEqual(model.lines.count, 1u);
    XCTAssertEqual(model.lines[0].startTimeMs, 3000);
}

- (void)testMetadataOnlyBlankAndStatic {
    XCTAssertEqual([SCLRCParser parse:@"\n \r\n" translation:nil].kind, SCLyricsUnavailable);
    XCTAssertEqual([SCLRCParser parse:@"[ti:Title][ar:Singer]" translation:nil].kind, SCLyricsUnavailable);
    XCTAssertEqual([SCLRCParser parse:@"静态歌词\nEnglish" translation:nil].kind, SCLyricsPlain);
}

- (void)testInstrumentalAndMissingFlags {
    XCTAssertEqual([self payload:@{@"nolyric" : @YES}].kind, SCLyricsInstrumental);
    XCTAssertEqual(([self payload:@{@"uncollected" : @YES, @"lrc" : @"[00:00]dummy"}].kind), SCLyricsUnavailable);
    XCTAssertEqual([self payload:@{}].kind, SCLyricsUnavailable);
    XCTAssertEqual([self payload:@{@"lrc" : @"[00:00]纯音乐，请欣赏"}].kind, SCLyricsInstrumental);
    XCTAssertEqual([self payload:@{@"lrc" : NSNull.null}].kind, SCLyricsUnavailable);
}

- (void)testInputLimits {
    NSString *huge = [@"x" stringByPaddingToLength:2 * 1024 * 1024 + 1 withString:@"x" startingAtIndex:0];
    XCTAssertEqual([SCLRCParser parse:huge translation:nil].kind, SCLyricsInvalid);
    NSString *longLine = [@"[00:00]" stringByPaddingToLength:65537 withString:@"x" startingAtIndex:0];
    XCTAssertEqual([SCLRCParser parse:longLine translation:nil].kind, SCLyricsInvalid);
}

- (void)testTranslationExactBeforeTolerance {
    SCLyricsModel *model = [self payload:@{
        @"lrc" : @"[00:01]A\n[00:01.1]B\n[00:02]C",
        @"tlyric" : @"[00:01.1]B译\n[00:02.15]C译\n[00:03]extra"
    }];
    XCTAssertNil(model.lines[0].translatedText);
    XCTAssertEqualObjects(model.lines[1].translatedText, @"B译");
    XCTAssertEqualObjects(model.lines[2].translatedText, @"C译");
}

- (void)testTranslationToleranceBoundAndNoReuse {
    SCLyricsModel *model =
        [self payload:@{@"lrc" : @"[00:01]A\n[00:01.2]B\n[00:02]C", @"tlyric" : @"[00:01.1]译\n[00:02.151]远"}];
    XCTAssertEqualObjects(model.lines[0].translatedText, @"译");
    XCTAssertNil(model.lines[1].translatedText);
    XCTAssertNil(model.lines[2].translatedText);
}

- (void)testDuplicateTranslationAndRomanization {
    SCLyricsModel *model = [self
        payload:@{@"lrc" : @"[00:01]A\n[00:01]B", @"tlyric" : @"[00:01]甲\n[00:01]乙", @"romalrc" : @"[00:01]roman"}];
    XCTAssertEqualObjects(model.lines[0].translatedText, @"甲\n乙");
    XCTAssertEqualObjects(model.lines[0].romanization, @"roman");
    XCTAssertTrue(model.hasRomanization);
}

- (void)testWordTimelineAndUTF16Ranges {
    SCLyricsModel *model =
        [self payload:@{@"yrc" : @"{\"t\":0}\n[1000,1000](1000,300,0)你(1400,600,0)🎵", @"ytlrc" : @"[00:01]you"}];
    XCTAssertTrue(model.hasWords);
    SCLyricLine *line = model.lines[0];
    XCTAssertEqual(line.startTimeMs, 1000);
    XCTAssertEqual(line.endTimeMs, 2000);
    XCTAssertEqual(line.words[1].textRange.length, 2u);
    XCTAssertEqualObjects([line.text substringWithRange:line.words[1].textRange], @"🎵");
    XCTAssertEqualObjects(line.translatedText, @"you");
    XCTAssertEqual([SCLyricsTimeline wordIndexInLine:line timeMs:999], NSNotFound);
    XCTAssertEqual([SCLyricsTimeline wordIndexInLine:line timeMs:1000], 0);
    XCTAssertEqualWithAccuracy([SCLyricsTimeline wordProgress:line.words[0] timeMs:1150], 0.5, 0.001);
    XCTAssertEqual([SCLyricsTimeline wordProgress:line.words[0] timeMs:1300], 1);
    XCTAssertEqual([SCLyricsTimeline wordIndexInLine:line timeMs:1350], 0);
    XCTAssertEqual([SCLyricsTimeline wordIndexInLine:line timeMs:1400], 1);
}

- (void)testZeroWordDuration {
    SCLyricsModel *model = [self payload:@{@"yrc" : @"[1000,1000](1000,0,0)A(1100,900,0)B"}];
    XCTAssertTrue(model.hasWords);
    XCTAssertEqual([SCLyricsTimeline wordProgress:model.lines[0].words[0] timeMs:999], 0);
    XCTAssertEqual([SCLyricsTimeline wordProgress:model.lines[0].words[0] timeMs:1000], 1);
}

- (void)testMalformedWordLyricsFallBack {
    for (NSString *word in @[
             @"[1000,0](1000,0,0)x",
             @"[1000,100](900,100,0)x",
             @"[1000,100](1000,200,0)x",
             @"[1000,100](1000,80,0)a(1010,10,0)b",
             @"bad"
         ]) {
        SCLyricsModel *model = [self payload:@{@"yrc" : word, @"lrc" : @"[00:01]fallback"}];
        XCTAssertFalse(model.hasWords);
        XCTAssertEqualObjects(model.lines[0].text, @"fallback");
    }
}

- (void)testExplicitGapsAndKnownDuration {
    SCLyricsModel *model = [self payload:@{@"yrc" : @"[1000,500](1000,500,0)a\n[2000,500](2000,500,0)b"}];
    SCLyricsTimeline *timeline = [[SCLyricsTimeline alloc] initWithLines:model.lines];
    XCTAssertEqual([timeline indexAtTimeMs:1000 durationMs:3000], 0);
    XCTAssertEqual([timeline indexAtTimeMs:1500 durationMs:3000], NSNotFound);
    XCTAssertEqual([timeline indexAtTimeMs:2000 durationMs:3000], 1);
    XCTAssertEqual([timeline indexAtTimeMs:2500 durationMs:3000], NSNotFound);
    SCLyricsTimeline *lrc =
        [[SCLyricsTimeline alloc] initWithLines:[SCLRCParser parse:@"[00:01]a" translation:nil].lines];
    XCTAssertEqual([lrc indexAtTimeMs:1001 durationMs:-1], 0);
    XCTAssertEqual([lrc indexAtTimeMs:3000 durationMs:3000], NSNotFound);
}

- (void)testCursorAndSeekBothDirections {
    SCLyricsTimeline *timeline = [[SCLyricsTimeline alloc]
        initWithLines:[SCLRCParser parse:@"[00:01]a\n[00:02]b\n[00:03]c" translation:nil].lines];
    XCTAssertEqual([timeline indexAtTimeMs:1000 durationMs:-1], 0);
    XCTAssertEqual([timeline indexAtTimeMs:1100 durationMs:-1], 0);
    XCTAssertEqual([timeline indexAtTimeMs:2000 durationMs:-1], 1);
    XCTAssertEqual(timeline.cursorHits, 2u);
    XCTAssertEqual([timeline indexAtTimeMs:3500 durationMs:-1], 2);
    XCTAssertEqual([timeline indexAtTimeMs:1000 durationMs:-1], 0);
    [timeline reset];
    XCTAssertEqual(timeline.cursor, NSNotFound);
    XCTAssertEqual([timeline indexAtTimeMs:0 durationMs:-1], NSNotFound);
}

- (void)testBlankTimestampEndsPreviousLine {
    NSArray<SCLyricLine *> *lines = [SCLRCParser parse:@"[00:01]a\n[00:02]\n[00:03]b" translation:nil].lines;
    XCTAssertEqual([SCLyricsTimeline indexInLines:lines atTimeMs:2000], NSNotFound);
}

- (void)testSafeMediaConversion {
    int64_t ms = -1;
    XCTAssertFalse(SCLyricsMilliseconds(NAN, &ms));
    XCTAssertFalse(SCLyricsMilliseconds(INFINITY, &ms));
    XCTAssertFalse(SCLyricsMilliseconds(-1, &ms));
    XCTAssertFalse(SCLyricsMilliseconds(DBL_MAX, &ms));
    XCTAssertEqual(ms, -1);
    XCTAssertTrue(SCLyricsMilliseconds(1.234, &ms));
    XCTAssertEqual(ms, 1234);
}

- (void)testImmutableCopies {
    NSMutableString *text = [@"A" mutableCopy];
    NSMutableArray *words = [NSMutableArray new];
    SCLyricLine *line = [[SCLyricLine alloc] initWithStart:1
                                                       end:2
                                                      text:text
                                               translation:nil
                                              romanization:nil
                                                     words:words];
    [text appendString:@"B"];
    [words addObject:@"invalid"];
    XCTAssertEqualObjects(line.text, @"A");
    XCTAssertEqual(line.words.count, 0u);
    XCTAssertThrows([line setValue:@5 forKey:@"startTimeMs"]);
}

- (void)testRandomizedBinaryAndCursorAgainstLinearOracle {
    NSMutableString *source = [NSMutableString new];
    for (NSUInteger i = 0; i < 1000; i++)
        [source appendFormat:@"[%02lu:%02lu.%03lu]line%lu\n", i / 60, i % 60, i % 100, i];
    NSArray<SCLyricLine *> *lines = [SCLRCParser parse:source translation:nil].lines;
    SCLyricsTimeline *timeline = [[SCLyricsTimeline alloc] initWithLines:lines];
    uint32_t seed = 42;
    for (NSUInteger sample = 0; sample < 10000; sample++) {
        seed = 1664525 * seed + 1013904223;
        int64_t time = seed % 1010000;
        NSInteger expected = NSNotFound;
        for (NSUInteger i = 0; i < lines.count; i++) {
            if (lines[i].startTimeMs <= time)
                expected = i;
            else
                break;
        }
        XCTAssertEqual([SCLyricsTimeline indexInLines:lines atTimeMs:time], expected);
        XCTAssertEqual([timeline indexAtTimeMs:time durationMs:-1], expected);
    }
}

- (void)testMalformedWordOnlyIsParseFailure {
    XCTAssertEqual([self payload:@{@"yrc" : @"broken"}].kind, SCLyricsInvalid);
}

- (void)testWordAxisDoesNotReuseLRCTagOffset {
    SCLyricsModel *model = [self payload:@{@"lrc" : @"[offset:500]\n[00:01]A", @"yrc" : @"[1000,500](1000,500,0)A"}];
    XCTAssertEqual(model.offsetMs, 0);
    XCTAssertEqual(model.lines.firstObject.startTimeMs, 1000);
    XCTAssertEqualObjects(model.metadata[@"lrcOffset"], @"500");
}

- (void)testLargeInputAndLookupTimings {
    NSMutableString *source = [NSMutableString new];
    for (NSUInteger i = 0; i < 10000; i++)
        [source appendFormat:@"[%02lu:%02lu]原创测试%lu\n", i / 60, i % 60, i];
    double start = NSDate.timeIntervalSinceReferenceDate;
    NSArray<SCLyricLine *> *lines = [SCLRCParser parse:source translation:nil].lines;
    double parse = NSDate.timeIntervalSinceReferenceDate - start;
    XCTAssertEqual(lines.count, 10000u);
    volatile NSInteger sink = 0;
    start = NSDate.timeIntervalSinceReferenceDate;
    for (NSUInteger sample = 0; sample < 20000; sample++) {
        int64_t time = (sample * 7919ull % 10000) * 1000;
        NSInteger found = NSNotFound;
        for (NSUInteger i = 0; i < lines.count; i++) {
            if (lines[i].startTimeMs <= time)
                found = i;
            else
                break;
        }
        sink = found;
    }
    double linear = NSDate.timeIntervalSinceReferenceDate - start;
    start = NSDate.timeIntervalSinceReferenceDate;
    for (NSUInteger sample = 0; sample < 20000; sample++)
        sink = [SCLyricsTimeline indexInLines:lines atTimeMs:(sample * 7919ull % 10000) * 1000];
    double binary = NSDate.timeIntervalSinceReferenceDate - start;
    SCLyricsTimeline *timeline = [[SCLyricsTimeline alloc] initWithLines:lines];
    start = NSDate.timeIntervalSinceReferenceDate;
    for (NSUInteger sample = 0; sample < 20000; sample++)
        sink = [timeline indexAtTimeMs:sample * 10 durationMs:-1];
    double cursor = NSDate.timeIntervalSinceReferenceDate - start;
    printf("TASK14_BENCH lines=%lu queries=20000 parse_ms=%.3f linear_ms=%.3f binary_ms=%.3f cursor_ms=%.3f "
           "cursor_hits=%lu sink=%ld\n",
           (unsigned long)lines.count,
           parse * 1000,
           linear * 1000,
           binary * 1000,
           cursor * 1000,
           (unsigned long)timeline.cursorHits,
           (long)sink);
}

@end
