#import "SCSearchResultModel.h"

@protocol SCSearchDataProviding <NSObject>
// Deliver results on the main thread. The controller discards superseded requests.
- (NSURLSessionTask *)loadQuery:(NSString *)query
                         filter:(NSString *)filter
                         offset:(NSUInteger)offset
                     completion:(void (^)(NSArray<id<SCMusicItem>> *, NSUInteger, NSError *))completion;
@optional
- (NSURLSessionTask *)loadSearchWords:(NSString *_Nullable)query
                           completion:(void (^)(NSArray<NSString *> *words, NSError *error))completion;
@end
@interface SCSearchDataProvider : NSObject <SCSearchDataProviding>
@property (class, nonatomic, readonly) NSArray<NSString *> *categories;
@end

@interface SCRemoteSearchProvider : NSObject <SCSearchDataProviding>
@end
@interface SCSearchHistory : NSObject
+ (NSArray<NSString *> *)entries;
+ (void)confirm:(NSString *)query;
+ (void)remove:(NSString *)query;
+ (void)clear;
@end
