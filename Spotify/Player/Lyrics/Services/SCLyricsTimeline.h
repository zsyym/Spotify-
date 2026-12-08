#import "SCLyricsModel.h"
NS_ASSUME_NONNULL_BEGIN
@interface SCLyricsTimeline : NSObject
@property (nonatomic, readonly) NSInteger cursor;
@property (nonatomic, readonly) NSUInteger binarySearches, cursorHits;
- (instancetype)initWithLines:(NSArray<SCLyricLine *> *)lines;
- (NSInteger)indexAtTimeMs:(int64_t)time durationMs:(int64_t)duration;
- (void)reset;
+ (NSInteger)indexInLines:(NSArray<SCLyricLine *> *)lines atTime:(NSTimeInterval)time;
+ (NSInteger)indexInLines:(NSArray<SCLyricLine *> *)lines atTimeMs:(int64_t)time;
+ (NSInteger)wordIndexInLine:(SCLyricLine *)line timeMs:(int64_t)time;
+ (double)wordProgress:(SCLyricWord *)word timeMs:(int64_t)time;
@end
NS_ASSUME_NONNULL_END
