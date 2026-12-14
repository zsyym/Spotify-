#import <Foundation/Foundation.h>

@class SCCacheStatistics;

NS_ASSUME_NONNULL_BEGIN
typedef NS_ENUM(NSInteger, SCAudioQuality) { SCAudioQualityUnknown, SCAudioQualityStandard, SCAudioQualityHigher };
typedef NS_ENUM(NSInteger, SCResourceAccess) {
    SCResourceAccessUnspecified,
    SCResourceAccessFullCandidate,
    SCResourceAccessTrial
};
typedef NS_ENUM(NSInteger, SCResourceError) {
    SCResourceInvalidResponse = 1,
    SCResourceUnavailable,
    SCResourceQualityUnavailable,
    SCResourceInvalidURL,
    SCResourceBusinessError
};
FOUNDATION_EXPORT NSString *const SCResourceErrorDomain;
FOUNDATION_EXPORT NSString *const SCResourceServiceStatusKey;
FOUNDATION_EXPORT NSString *_Nullable SCQualityParameter(SCAudioQuality quality);

@interface SCPlaybackResource : NSObject
@property (nonatomic, copy, readonly) NSString *trackID;
@property (nonatomic, copy, readonly) NSURL *audioURL;
@property (nonatomic, readonly) SCAudioQuality requestedQuality;
@property (nonatomic, readonly) SCAudioQuality actualQuality;
@property (nonatomic, copy, readonly, nullable) NSString *reportedLevel;
@property (nonatomic, readonly) SCResourceAccess access;
@property (nonatomic, copy, readonly, nullable) NSNumber *trialStart, *trialEnd, *bitrate, *fileSize,
    *durationMilliseconds, *reportedExpiry;
@property (nonatomic, copy, readonly, nullable) NSString *format, *encoding;
@property (nonatomic, copy, readonly) NSDate *obtainedAt;
/// Conservative deadline for local reuse, not a guarantee of CDN availability.
@property (nonatomic, copy, readonly, nullable) NSDate *reuseUntil;
+ (nullable instancetype)resourceFromResponse:(id)json
                                      trackID:(NSString *)trackID
                                      quality:(SCAudioQuality)quality
                                     obtained:(NSDate *)obtained
                                   reuseUntil:(nullable NSDate *)deadline
                                        error:(NSError **)error;
- (instancetype)init NS_UNAVAILABLE;
@end

typedef void (^SCResourceCompletion)(SCPlaybackResource *_Nullable resource, NSError *_Nullable error);
@protocol SCResourceProviding <NSObject>
/// Main-thread entry and completion. Cancel only the returned consumer task.
- (nullable NSURLSessionTask *)resourceForTrack:(NSString *)trackID
                                        quality:(SCAudioQuality)quality
                                     completion:(SCResourceCompletion)completion;
@optional
- (void)invalidateTrack:(NSString *)trackID quality:(SCAudioQuality)quality;
@end

@interface SCPlaybackResourceProvider : NSObject <SCResourceProviding>
@property (nonatomic, readonly) SCCacheStatistics *cacheStatistics;
- (instancetype)initWithService:(id<SCResourceProviding>)service;
- (void)clearCache;
@end
NS_ASSUME_NONNULL_END
