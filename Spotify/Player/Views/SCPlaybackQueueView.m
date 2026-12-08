#import "SCPlaybackQueueView.h"
#import "SCPlayerStyle.h"

@interface SCPlaybackQueueView ()

@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIView *divider;

@end

@implementation SCPlaybackQueueView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = SCColor.background;

    self.titleLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:22
                                                                          weight:UIFontWeightBold
                                                                       textStyle:UIFontTextStyleTitle2]
                                            color:SCColor.textPrimary
                                            lines:1];
    self.titleLabel.text = @"Playing Queue";
    self.titleLabel.accessibilityTraits |= UIAccessibilityTraitHeader;

    _closeButton = [SCIcon glassCircleButtonWithSymbol:@"xmark" pointSize:14 accessibilityLabel:@"Close queue"];

    _clearButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.clearButton setTitle:@"Clear next up" forState:UIControlStateNormal];
    self.clearButton.tintColor = SCColor.textSecondary;
    _emptyLabel = [UILabel new];
    self.emptyLabel.text = @"Your queue is empty";
    self.emptyLabel.textColor = SCColor.textSecondary;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    [self addSubview:self.clearButton];
    [self addSubview:self.emptyLabel];
    _modeLabel = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:1];
    self.modeLabel.textAlignment = NSTextAlignmentRight;
    [self addSubview:self.modeLabel];
    self.divider = [UIView new];
    self.divider.backgroundColor = SCColor.hairline;

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.backgroundColor = UIColor.clearColor;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.sectionHeaderTopPadding = SCSpacingXS;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 68;
    self.tableView.showsVerticalScrollIndicator = NO;
    self.tableView.contentInset = UIEdgeInsetsMake(SCSpacingXXS, 0, SCSpacingXL, 0);

    [self addSubview:self.titleLabel];
    [self addSubview:self.closeButton];
    [self addSubview:self.divider];
    [self addSubview:self.tableView];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.clearButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.closeButton.mas_bottom).offset(8);
        make.leading.equalTo(self).offset(SCSpacingLG);
        make.height.mas_equalTo(36);
    }];
    [self.modeLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerY.equalTo(self.clearButton);
        make.leading.greaterThanOrEqualTo(self.clearButton.mas_trailing).offset(SCSpacingXS);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight).offset(-SCSpacingLG);
    }];
    [self.emptyLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self);
        make.leading.trailing.equalTo(self);
    }];
    [self.closeButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.mas_safeAreaLayoutGuideTop).offset(SCSpacingMD);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight).offset(-SCSpacingLG);
        make.size.mas_equalTo(CGSizeMake(36, 36));
    }];
    [self.titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft).offset(SCSpacingLG);
        make.centerY.equalTo(self.closeButton);
        make.right.lessThanOrEqualTo(self.closeButton.mas_left).offset(-SCSpacingSM);
    }];
    [self.divider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.clearButton.mas_bottom).offset(SCSpacingSM);
        make.leading.trailing.equalTo(self);
        make.height.mas_equalTo(0.5);
    }];
    [self.tableView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.divider.mas_bottom);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight);
        make.bottom.equalTo(self.mas_safeAreaLayoutGuideBottom);
    }];
}

@end
