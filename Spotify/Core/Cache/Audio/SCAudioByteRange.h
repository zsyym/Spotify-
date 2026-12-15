#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
/// 非空、左闭右开，所有偏移量都是字节。
@interface SCAudioByteRange : NSObject
@property (nonatomic, assign, readonly) int64_t start;
@property (nonatomic, assign, readonly) int64_t end;
@property (nonatomic, assign, readonly) int64_t length;
+ (nullable instancetype)rangeFrom:(int64_t)start length:(int64_t)length;
- (nullable SCAudioByteRange *)intersection:(SCAudioByteRange *)other;
- (NSString *)rangeHeader;
- (instancetype)init NS_UNAVAILABLE;
@end

/// 在所属队列内使用，合并重叠或相邻区间。
@interface SCAudioRangeSet : NSObject
@property (nonatomic, copy, readonly) NSArray<SCAudioByteRange *> *ranges;
- (void)addRange:(SCAudioByteRange *)range;
- (NSArray<SCAudioByteRange *> *)missingInRange:(SCAudioByteRange *)range;
@end
NS_ASSUME_NONNULL_END
