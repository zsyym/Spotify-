#import "SCHomeShortcutCell.h"
#import "SCArtworkImageView.h"
#import "SCMusicStyle.h"

@interface SCHomeShortcutCell ()

@property (nonatomic, strong) SCArtworkImageView *coverView;
@property (nonatomic, strong) UILabel *titleLabel;

@end

@implementation SCHomeShortcutCell

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) {
        return nil;
    }
    [self setupUI];
    [self setupConstraints];
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.coverView cancelArtworkLoad];
}

#pragma mark - Public Methods

- (void)configureWithItem:(id<SCMusicItem>)item {
    NSURL *url = [(NSObject *)item respondsToSelector:@selector(artworkURL)] ? item.artworkURL : nil;
    [self.coverView showURL:url placeholderName:item.artworkName];
    self.titleLabel.text = item.title;
    self.accessibilityLabel = item.title;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.contentView.backgroundColor = highlighted ? SCColor.surfaceElevated : SCColor.surface;
    [SCAnimation animatePressOnView:self.contentView pressed:highlighted];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.contentView.backgroundColor = SCColor.surface;
    self.contentView.layer.cornerRadius = SCCornerRadiusMD;
    self.contentView.layer.borderWidth = 0.5;
    self.contentView.layer.borderColor = SCColor.hairline.CGColor;
    self.contentView.clipsToBounds = YES;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;

    self.coverView = [SCArtworkImageView new];
    self.coverView.contentMode = UIViewContentModeScaleAspectFill;
    self.coverView.clipsToBounds = YES;

    self.titleLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:13 weight:UIFontWeightSemibold]
                                            color:SCColor.textPrimary
                                            lines:2];
    [self.contentView addSubview:self.coverView];
    [self.contentView addSubview:self.titleLabel];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.coverView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.top.bottom.equalTo(self.contentView);
        make.width.equalTo(self.coverView.mas_height);
    }];
    [self.titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.coverView.mas_trailing).offset(SCSpacingXS + 2);
        make.trailing.equalTo(self.contentView).offset(-SCSpacingXS);
        make.centerY.equalTo(self.contentView);
        make.top.greaterThanOrEqualTo(self.contentView).offset(6);
        make.bottom.lessThanOrEqualTo(self.contentView).offset(-6);
    }];
}

@end
