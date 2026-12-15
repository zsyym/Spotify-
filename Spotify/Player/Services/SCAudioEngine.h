#import <Foundation/Foundation.h>

@class SCPlaybackResource;

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SCAudioEngineState) {
    SCAudioEngineIdle,
    SCAudioEnginePreparing,
    SCAudioEngineReady,
    SCAudioEnginePlaying,
    SCAudioEnginePaused,
    SCAudioEngineBuffering,
    SCAudioEngineEnded,
    SCAudioEngineFailed
};

// All commands and callbacks run on the main thread. Session identifies a single preparation.
@protocol SCAudioEngineDelegate <NSObject>
- (void)session:(NSUInteger)session changedState:(SCAudioEngineState)state error:(nullable NSError *)error;
- (void)session:(NSUInteger)session updatedTime:(NSTimeInterval)time duration:(NSTimeInterval)duration;
@optional
- (void)session:(NSUInteger)session updatedLyricsOffset:(NSTimeInterval)offset rate:(double)rate;
- (void)session:(NSUInteger)session updatedBuffer:(NSTimeInterval)end;
@end

@protocol SCAudioEngine <NSObject>
@optional
- (void)resetMediaServices;
- (void)prepareResource:(SCPlaybackResource *)resource startTime:(NSTimeInterval)startTime session:(NSUInteger)session;
@required
@property (nonatomic, weak, nullable) id<SCAudioEngineDelegate> delegate;
- (void)prepareURL:(NSURL *)url
        trialStart:(NSTimeInterval)trialStart
     durationLimit:(NSTimeInterval)limit
         startTime:(NSTimeInterval)start
           session:(NSUInteger)session;
- (void)play;
- (void)pause;
- (void)seekTo:(NSTimeInterval)seconds;
- (void)seekTo:(NSTimeInterval)seconds completion:(void (^)(BOOL finished))completion;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
