#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SCStateViewKind) {
    SCStateViewKindHidden,
    SCStateViewKindLoading,
    SCStateViewKindEmpty,
    SCStateViewKindError
};

@interface SCStateView : UIView

@property (nonatomic, copy, nullable) dispatch_block_t actionHandler;

- (void)showLoadingWithMessage:(NSString *)message;
- (void)showEmptyWithSymbol:(NSString *)symbol title:(NSString *)title subtitle:(nullable NSString *)subtitle;
- (void)showErrorWithTitle:(NSString *)title
                  subtitle:(nullable NSString *)subtitle
               actionTitle:(nullable NSString *)actionTitle;
- (void)clear;

@end

NS_ASSUME_NONNULL_END
