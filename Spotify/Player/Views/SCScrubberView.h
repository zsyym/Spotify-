#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SCScrubberView : UIControl

@property (nonatomic, assign) float value;
@property (nonatomic, assign) float maximumValue;
@property (nonatomic, copy, nullable) void (^scrubbingStateChanged)(BOOL scrubbing);

@end

NS_ASSUME_NONNULL_END
