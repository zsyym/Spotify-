#import "SCCategoryCell.h"
#import "SCMusicStyle.h"

@interface SCCategoryCell ()

@property (nonatomic, strong) CAGradientLayer *sheenLayer;
@property (nonatomic, strong) UILabel *label;
@property (nonatomic, strong) UIView *artworkShadow;
@property (nonatomic, strong) UIImageView *art;

@end

@implementation SCCategoryCell

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.sheenLayer.frame = self.contentView.bounds;
    self.artworkShadow.layer.shadowPath =
        [UIBezierPath bezierPathWithRoundedRect:self.artworkShadow.bounds cornerRadius:SCCornerRadiusSM].CGPath;
    [CATransaction commit];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [SCAnimation animatePressOnView:self.contentView pressed:highlighted];
}

#pragma mark - Public Methods

- (void)showCategory:(NSString *)category atIndex:(NSUInteger)index {
    static const uint32_t palette[] = {0x7D2E49,
                                       0x8F3D1B,
                                       0x782831,
                                       0x3B3E78,
                                       0x734F1E,
                                       0x45456E,
                                       0x753552,
                                       0x29574D,
                                       0x255970,
                                       0x345E3B,
                                       0x63432A,
                                       0x3C5270};
    self.label.text = category;
    self.contentView.backgroundColor = [SCColor colorWithHex:palette[index % 12]];
    self.art.image = [UIImage imageNamed:[NSString stringWithFormat:@"SCCover%02lu", (unsigned long)(index % 12)]];
    self.accessibilityLabel = category;
}

#pragma mark - UI Setup

- (void)setupUI {
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;

    self.contentView.layer.cornerRadius = SCCornerRadiusLG;
    self.contentView.layer.borderWidth = 0.5;
    self.contentView.layer.borderColor = SCColor.hairline.CGColor;
    self.contentView.clipsToBounds = YES;

    self.sheenLayer = [CAGradientLayer layer];
    self.sheenLayer.colors = @[
        (id)[UIColor colorWithWhite:1.0 alpha:0.14].CGColor,
        (id)UIColor.clearColor.CGColor,
        (id)[UIColor colorWithWhite:0.0 alpha:0.26].CGColor
    ];
    self.sheenLayer.locations = @[ @0.0, @0.45, @1.0 ];
    self.sheenLayer.startPoint = CGPointMake(0.0, 0.0);
    self.sheenLayer.endPoint = CGPointMake(1.0, 1.0);
    [self.contentView.layer addSublayer:self.sheenLayer];

    self.artworkShadow = [UIView new];
    self.artworkShadow.transform = CGAffineTransformMakeRotation(0.24);
    self.artworkShadow.layer.shadowColor = UIColor.blackColor.CGColor;
    self.artworkShadow.layer.shadowOpacity = 0.42;
    self.artworkShadow.layer.shadowRadius = 8;
    self.artworkShadow.layer.shadowOffset = CGSizeMake(-2, 4);

    self.art = [UIImageView new];
    self.art.contentMode = UIViewContentModeScaleAspectFill;
    self.art.layer.cornerRadius = SCCornerRadiusSM;
    self.art.clipsToBounds = YES;
    [self.artworkShadow addSubview:self.art];

    self.label = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:17 weight:UIFontWeightBold]
                                       color:SCColor.textPrimary
                                       lines:2];

    [self.contentView addSubview:self.artworkShadow];
    [self.contentView addSubview:self.label];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.label mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.top.equalTo(self.contentView).offset(SCSpacingSM + 2);
        make.trailing.equalTo(self.contentView).offset(-56);
    }];
    [self.artworkShadow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(68, 68));
        make.trailing.equalTo(self.contentView).offset(10);
        make.bottom.equalTo(self.contentView).offset(12);
    }];
    [self.art mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.artworkShadow);
    }];
}

@end
