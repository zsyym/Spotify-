#import "SCMusicStyle.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCMusicBrowserView : UIView

@property (nonatomic, strong, readonly) UITextField *field;
@property (nonatomic, strong, readonly) UIButton *cancelButton;
@property (nonatomic, strong, readonly) UIView *searchRow;
@property (nonatomic, strong, readonly) UIScrollView *filterStrip;
@property (nonatomic, strong, readonly) UIStackView *headingRow;
@property (nonatomic, strong, readonly) UIStackView *toolsRow;
@property (nonatomic, strong, readonly) UILabel *heading;
@property (nonatomic, strong, readonly) UILabel *sectionTitle;
@property (nonatomic, strong, readonly) UICollectionView *collection;
@property (nonatomic, strong, readonly) UILabel *emptyLabel;
@property (nonatomic, strong, readonly) SCStateView *stateView;
@property (nonatomic, copy, nullable) void (^filterAction)(NSString *filter);

// Subclasses extend these methods after calling super.
- (void)setupUI;
- (void)setupConstraints;
- (void)installFilters:(NSArray<NSString *> *)titles;
- (void)selectFilter:(nullable NSString *)title;
- (void)setSearchFocused:(BOOL)focused;
- (void)setPlaceholderText:(NSString *)placeholder;
- (UIButton *)iconButton:(NSString *)symbol label:(NSString *)label;

@end

NS_ASSUME_NONNULL_END
