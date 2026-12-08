#import <UIKit/UIKit.h>
#import "SCHomeSectionModel.h"

NS_ASSUME_NONNULL_BEGIN

@class SCHomeHeaderView;
@interface SCHomeView : UIView

@property (nonatomic, strong, readonly) UICollectionView *collectionView;
@property (nonatomic, strong, readonly) SCHomeHeaderView *headerView;

- (void)showSections:(NSArray<SCHomeSectionModel *> *)sections;
- (void)updateScrollProgress;
- (BOOL)isThreeRowSectionAtIndex:(NSInteger)index;
- (BOOL)isWaterfallSectionAtIndex:(NSInteger)index;

@end

NS_ASSUME_NONNULL_END
