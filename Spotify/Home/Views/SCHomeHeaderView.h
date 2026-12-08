#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SCHomeHeaderView : UIView

@property (nonatomic, copy, nullable) void (^profileAction)(void);
@property (nonatomic, copy, readonly) NSString *selectedFilter;

- (void)updateScrollProgress:(CGFloat)progress;

@end

NS_ASSUME_NONNULL_END
