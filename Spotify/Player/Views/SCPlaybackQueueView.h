#import <UIKit/UIKit.h>

@interface SCPlaybackQueueView : UIView
@property (nonatomic, strong, readonly) UITableView *tableView;
@property (nonatomic, strong, readonly) UIButton *closeButton;
@property (nonatomic, strong, readonly) UIButton *clearButton;
@property (nonatomic, strong, readonly) UILabel *emptyLabel;
@property (nonatomic, strong, readonly) UILabel *modeLabel;
@end
