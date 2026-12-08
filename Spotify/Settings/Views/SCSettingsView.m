#import "SCSettingsView.h"
#import "SCPlayerStyle.h"

@interface SCSettingsView ()

@property (nonatomic, strong) UILabel *heading;
@property (nonatomic, strong) UILabel *note;
@property (nonatomic, strong) UIStackView *header;

@end

@implementation SCSettingsView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

#pragma mark - Public Methods

- (void)showTitle:(NSString *)title note:(NSString *)note {
    self.heading.text = title;
    self.note.text = note;
    self.note.hidden = !note.length;
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = SCColor.background;
    _back = [SCIcon glassCircleButtonWithSymbol:@"chevron.backward" pointSize:16 accessibilityLabel:@"Back"];
    [self addSubview:_back];

    self.heading = [SCTypography labelWithFont:SCTypography.pageTitle color:SCColor.textPrimary lines:2];
    self.note = [SCTypography labelWithFont:SCTypography.body color:SCColor.textSecondary lines:0];
    self.header = [[UIStackView alloc] initWithArrangedSubviews:@[ self.heading, self.note ]];
    self.header.axis = UILayoutConstraintAxisVertical;
    self.header.spacing = 6;
    [self addSubview:self.header];

    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    _table.backgroundColor = SCColor.background;
    _table.separatorColor = SCColor.hairline;
    _table.rowHeight = UITableViewAutomaticDimension;
    _table.estimatedRowHeight = 68;
    _table.sectionHeaderHeight = SCSpacingSM;
    _table.sectionFooterHeight = SCSpacingXXS;
    _table.showsVerticalScrollIndicator = NO;
    [self addSubview:_table];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.back mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft).offset(SCPageHorizontalMargin);
        make.top.equalTo(self.mas_safeAreaLayoutGuideTop).offset(6);
        make.size.mas_equalTo(CGSizeMake(36, 36));
    }];
    [self.header mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft).offset(SCSpacingLG);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight).offset(-SCSpacingLG);
        make.top.equalTo(self.back.mas_bottom).offset(SCSpacingSM);
    }];
    [self.table mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.header.mas_bottom).offset(SCSpacingXS);
        make.left.equalTo(self.mas_safeAreaLayoutGuideLeft);
        make.right.equalTo(self.mas_safeAreaLayoutGuideRight);
        make.bottom.equalTo(self.mas_safeAreaLayoutGuideBottom);
    }];
}

@end
