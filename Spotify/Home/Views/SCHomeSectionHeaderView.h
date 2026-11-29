#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SCHomeSectionHeaderView : UICollectionReusableView

@property (nonatomic, copy, nullable) void (^retryAction)(void);

- (void)configureTitle:(NSString *)title;
- (void)configureTitle:(NSString *)title message:(nullable NSString *)message allowsRetry:(BOOL)allowsRetry;
- (void)configureTitle:(NSString *)title
               message:(nullable NSString *)message
               loading:(BOOL)loading
           allowsRetry:(BOOL)allowsRetry;

@end

NS_ASSUME_NONNULL_END
