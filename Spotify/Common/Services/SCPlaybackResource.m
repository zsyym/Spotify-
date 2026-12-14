#import "SCPlaybackResource.h"
#import "SCMemoryCache.h"
#import <YYModel/YYModel.h>
NSString *const SCResourceServiceStatusKey = @"SCResourceServiceStatus";
NSString *const SCResourceErrorDomain = @"SCPlaybackResourceErrorDomain";
NSString *SCQualityParameter(SCAudioQuality quality) {
    switch (quality) {
        case SCAudioQualityStandard:
            return @"standard";
        case SCAudioQualityHigher:
            return @"higher";
        default:
            return nil;
    }
}

@interface SCPlaybackURLDTO : NSObject
@property (nonatomic, copy) NSString *url, *level, *type, *encodeType;
@end
@implementation SCPlaybackURLDTO
@end

static NSNumber *SCNumber(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() &&
                   [value doubleValue] >= 0
               ? value
               : nil;
}
static NSString *SCString(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}
static id SCReject(NSError **out, SCResourceError code, NSString *message) {
    if (out)
        *out = [NSError errorWithDomain:SCResourceErrorDomain
                                   code:code
                               userInfo:@{NSLocalizedDescriptionKey : message}];
    return nil;
}
static id SCRejectStatus(NSError **out, SCResourceError code, NSNumber *status, NSString *message) {
    if (out)
        *out = [NSError errorWithDomain:SCResourceErrorDomain
                                   code:code
                               userInfo:@{NSLocalizedDescriptionKey : message, SCResourceServiceStatusKey : status}];
    return nil;
}
@implementation SCPlaybackResource
+ (instancetype)resourceFromResponse:(id)json
                             trackID:(NSString *)trackID
                             quality:(SCAudioQuality)quality
                            obtained:(NSDate *)obtained
                          reuseUntil:(NSDate *)deadline
                               error:(NSError **)error {
    if (![json isKindOfClass:NSDictionary.class] || !SCNumber(json[@"code"]))
        return SCReject(error, SCResourceInvalidResponse, @"Invalid resource response.");
    if (![json[@"code"] isEqual:@200])
        return SCRejectStatus(error, SCResourceBusinessError, json[@"code"], @"Music service rejected the request.");
    NSArray *rows = json[@"data"];
    if (![rows isKindOfClass:NSArray.class])
        return SCReject(error, SCResourceInvalidResponse, @"Invalid resource list.");
    if (!rows.count)
        return SCReject(error, SCResourceUnavailable, @"No resource available.");
    NSDictionary *row = rows.firstObject;
    if (rows.count != 1 || ![row isKindOfClass:NSDictionary.class] ||
        ![SCNumber(row[@"id"]).stringValue isEqual:trackID] || !SCNumber(row[@"code"]))
        return SCReject(error, SCResourceInvalidResponse, @"Unexpected resource identity or status.");
    if (![row[@"code"] isEqual:@200] || !row[@"url"] || row[@"url"] == NSNull.null || [row[@"url"] isEqual:@""])
        return SCRejectStatus(error, SCResourceUnavailable, row[@"code"], @"Resource unavailable.");
    SCPlaybackURLDTO *dto = [SCPlaybackURLDTO yy_modelWithDictionary:row];
    NSURL *url = SCString(row[@"url"]) ? [NSURL URLWithString:dto.url] : nil;
    if (!url.host.length || url.user || url.password ||
        ![@[ @"https", @"http" ] containsObject:url.scheme.lowercaseString])
        return SCReject(error, SCResourceInvalidURL, @"Invalid audio address.");
    id trial = row[@"freeTrialInfo"];
    if (trial && trial != NSNull.null &&
        (![trial isKindOfClass:NSDictionary.class] || !SCNumber(trial[@"start"]) || !SCNumber(trial[@"end"]) ||
         [trial[@"end"] compare:trial[@"start"]] != NSOrderedDescending))
        return SCReject(error, SCResourceInvalidResponse, @"Invalid trial limits.");
    return [[self alloc] initWithRow:row
                                 dto:dto
                                 url:url
                             trackID:trackID
                             quality:quality
                            obtained:obtained
                            deadline:deadline];
}
- (instancetype)initWithRow:(NSDictionary *)row
                        dto:(SCPlaybackURLDTO *)dto
                        url:(NSURL *)url
                    trackID:(NSString *)trackID
                    quality:(SCAudioQuality)quality
                   obtained:(NSDate *)obtained
                   deadline:(NSDate *)deadline {
    if ((self = [super init])) {
        _audioURL = url.copy;
        _trackID = trackID.copy;
        _requestedQuality = quality;
        _reportedLevel = SCString(row[@"level"]).copy;
        _actualQuality = [dto.level isEqual:@"standard"] ? SCAudioQualityStandard
                         : [dto.level isEqual:@"higher"] ? SCAudioQualityHigher
                                                         : SCAudioQualityUnknown;
        id trial = row[@"freeTrialInfo"];
        _access = [trial isKindOfClass:NSDictionary.class] ? SCResourceAccessTrial
                  : trial == NSNull.null                   ? SCResourceAccessFullCandidate
                                                           : SCResourceAccessUnspecified;
        if (_access == SCResourceAccessTrial) {
            _trialStart = trial[@"start"];
            _trialEnd = trial[@"end"];
        }
        _bitrate = SCNumber(row[@"br"]);
        _fileSize = SCNumber(row[@"size"]);
        _durationMilliseconds = SCNumber(row[@"time"]);
        _reportedExpiry = SCNumber(row[@"expi"]);
        _format = SCString(row[@"type"]).copy;
        _encoding = SCString(row[@"encodeType"]).copy;
        _obtainedAt = obtained.copy;
        if (_reportedExpiry.doubleValue > 0)
            _reuseUntil = deadline.copy;
    }
    return self;
}
@end

@interface SCPlaybackResourceProvider ()
@property (nonatomic, strong) id<SCResourceProviding> service;
@property (nonatomic, strong) SCMemoryCache<NSString *, SCPlaybackResource *> *cache;
@end
@implementation SCPlaybackResourceProvider
- (instancetype)initWithService:(id<SCResourceProviding>)service {
    if ((self = [super init])) {
        _service = service;
        SCMemoryCacheConfiguration *config = [SCMemoryCacheConfiguration defaultConfiguration];
        config.name = @"com.spotify.cache.playback-resource";
        config.countLimit = 32;
        config.shouldRemoveAllObjectsOnMemoryWarning = YES;
        _cache = [[SCMemoryCache alloc] initWithConfiguration:config];
    }
    return self;
}
- (void)invalidateTrack:(NSString *)trackID quality:(SCAudioQuality)quality {
    [self.cache removeObjectForKey:[NSString stringWithFormat:@"%@/%ld", trackID, (long)quality]];
}
- (void)clearCache {
    NSAssert(NSThread.isMainThread, @"Main thread only");
    [self.cache removeAllObjects];
}
- (SCCacheStatistics *)cacheStatistics {
    return [self.cache statisticsSnapshot];
}
- (NSURLSessionTask *)resourceForTrack:(NSString *)trackID
                               quality:(SCAudioQuality)quality
                            completion:(SCResourceCompletion)completion {
    NSAssert(NSThread.isMainThread, @"Main thread only");
    NSString *key = [NSString stringWithFormat:@"%@/%ld", trackID, (long)quality];
    SCMemoryCache<NSString *, SCPlaybackResource *> *cache = self.cache;
    SCPlaybackResource *hit = [cache objectForKey:key];
    if (hit && hit.reuseUntil.timeIntervalSinceNow > 5) {
#if DEBUG
        NSLog(@"[Resource] cache hit id=%@ quality=%ld", trackID, (long)quality);
#endif
        completion(hit, nil);
        return nil;
    }
    if (hit) {
        [cache removeObjectForKey:key];
    }
    return [self.service resourceForTrack:trackID
                                  quality:quality
                               completion:^(SCPlaybackResource *resource, NSError *error) {
                                   if (!error && resource.reuseUntil.timeIntervalSinceNow > 5 &&
                                       [trackID isEqual:resource.trackID] && quality == resource.requestedQuality) {
                                       // 预留 5 秒安全余量，将 CDN 绝对截止时间折算为单调时钟有效期。
                                       NSDate *safeDeadline = [resource.reuseUntil dateByAddingTimeInterval:-5.0];
                                       [cache setObject:resource forKey:key cost:0 expirationDate:safeDeadline];
                                   }
                                   completion(resource, error);
                               }];
}
@end
