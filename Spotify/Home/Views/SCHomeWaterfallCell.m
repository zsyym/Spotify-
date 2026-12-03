#import "SCHomeWaterfallCell.h"
#import "SCArtworkImageView.h"
#import "SCMusicStyle.h"

@interface SCHomeWaterfallCell ()

@property (nonatomic, strong) SCArtworkImageView *coverView;
@property (nonatomic, strong) UIView *badgeContainer;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UIView *playBadge;
@property (nonatomic, strong) UIImageView *playGlyph;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIStackView *textStack;

@end

@implementation SCHomeWaterfallCell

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
    self.titleLabel.text = nil;
    self.subtitleLabel.text = nil;
    self.badgeContainer.hidden = YES;
}

#pragma mark - Public Methods

+ (CGFloat)estimatedTextBlockHeightForItem:(id<SCMusicItem>)item width:(CGFloat)width {
    CGFloat textWidth = MAX(40.0, width - 20.0);

    UIFont *titleFont = [SCTypography scaledFontOfSize:14 weight:UIFontWeightSemibold];
    CGRect titleRect = [item.title ?: @"" boundingRectWithSize:CGSizeMake(textWidth, CGFLOAT_MAX)
                                                       options:NSStringDrawingUsesLineFragmentOrigin
                                                    attributes:@{NSFontAttributeName : titleFont}
                                                       context:nil];
    CGFloat titleHeight = ceil(MIN(titleRect.size.height, titleFont.lineHeight * 2.0));

    CGFloat subtitleHeight = 0.0;
    if (item.subtitle.length > 0) {
        UIFont *subtitleFont = SCTypography.caption;
        CGRect subRect = [item.subtitle boundingRectWithSize:CGSizeMake(textWidth, CGFLOAT_MAX)
                                                     options:NSStringDrawingUsesLineFragmentOrigin
                                                  attributes:@{NSFontAttributeName : subtitleFont}
                                                     context:nil];
        subtitleHeight = ceil(MIN(subRect.size.height, subtitleFont.lineHeight * 2.0));
    }
    return 10.0 + titleHeight + (subtitleHeight > 0.0 ? 4.0 + subtitleHeight : 0.0) + 10.0;
}

+ (CGFloat)estimatedHeightForItem:(id<SCMusicItem>)item width:(CGFloat)width aspectRatio:(CGFloat)aspectRatio {
    return ceil(width * aspectRatio) + [self estimatedTextBlockHeightForItem:item width:width];
}

- (void)configureWithItem:(id<SCMusicItem>)item badge:(nullable NSString *)badge {
    NSURL *artworkURL = [item respondsToSelector:@selector(artworkURL)] ? item.artworkURL : nil;
    [self.coverView showURL:artworkURL placeholderName:item.artworkName];
    self.titleLabel.text = item.title;
    self.subtitleLabel.text = item.subtitle;
    self.subtitleLabel.hidden = (item.subtitle.length == 0);

    BOOL hasBadge = badge.length > 0;
    self.badgeContainer.hidden = !hasBadge;
    self.badgeLabel.text = badge;

    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", item.title ?: @"", item.subtitle ?: @""];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [SCAnimation animatePressOnView:self pressed:highlighted];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;

    self.contentView.backgroundColor = SCColor.surface;
    self.contentView.layer.cornerRadius = SCCornerRadiusLG;
    self.contentView.layer.borderWidth = 0.5;
    self.contentView.layer.borderColor = SCColor.hairline.CGColor;
    self.contentView.clipsToBounds = YES;

    self.coverView = [SCArtworkImageView new];
    self.coverView.thumbnailSide = 260;
    self.coverView.contentMode = UIViewContentModeScaleAspectFill;
    self.coverView.clipsToBounds = YES;

    self.badgeContainer = [UIView new];
    self.badgeContainer.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.55];
    self.badgeContainer.layer.cornerRadius = 9.0;
    self.badgeContainer.layer.borderWidth = 0.5;
    self.badgeContainer.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.14].CGColor;
    self.badgeContainer.hidden = YES;

    self.badgeLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:10 weight:UIFontWeightSemibold]
                                            color:SCColor.textPrimary
                                            lines:1];
    [self.badgeContainer addSubview:self.badgeLabel];

    self.playBadge = [UIView new];
    self.playBadge.backgroundColor = [SCColor.primaryGreen colorWithAlphaComponent:0.95];
    self.playBadge.layer.cornerRadius = 15.0;
    self.playBadge.layer.shadowColor = UIColor.blackColor.CGColor;
    self.playBadge.layer.shadowOpacity = 0.35;
    self.playBadge.layer.shadowRadius = 6.0;
    self.playBadge.layer.shadowOffset = CGSizeMake(0, 2);
    self.playBadge.userInteractionEnabled = NO;

    self.playGlyph = [[UIImageView alloc] initWithImage:[SCIcon symbolNamed:@"play.fill"
                                                                  pointSize:11
                                                                     weight:UIImageSymbolWeightBold]];
    self.playGlyph.tintColor = SCColor.deepBackground;
    self.playGlyph.contentMode = UIViewContentModeScaleAspectFit;
    [self.playBadge addSubview:self.playGlyph];

    self.titleLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:14 weight:UIFontWeightSemibold]
                                            color:SCColor.textPrimary
                                            lines:2];
    self.subtitleLabel = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:2];
    [self.titleLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    [self.titleLabel setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                     forAxis:UILayoutConstraintAxisVertical];
    [self.subtitleLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    [self.subtitleLabel setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                        forAxis:UILayoutConstraintAxisVertical];

    self.textStack = [[UIStackView alloc] initWithArrangedSubviews:@[ self.titleLabel, self.subtitleLabel ]];
    self.textStack.axis = UILayoutConstraintAxisVertical;
    self.textStack.spacing = 4;

    for (UIView *subview in @[ self.coverView, self.badgeContainer, self.playBadge, self.textStack ]) {
        [self.contentView addSubview:subview];
    }
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.textStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.contentView).offset(10);
        make.trailing.equalTo(self.contentView).offset(-10);
        make.bottom.equalTo(self.contentView).offset(-10);
    }];
    [self.coverView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.leading.trailing.equalTo(self.contentView);
        make.bottom.equalTo(self.textStack.mas_top).offset(-10);
    }];
    [self.badgeContainer mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.coverView).offset(SCSpacingXS);
        make.leading.equalTo(self.coverView).offset(SCSpacingXS);
        make.height.mas_equalTo(18);
    }];
    [self.badgeLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.badgeContainer).offset(7);
        make.trailing.equalTo(self.badgeContainer).offset(-7);
        make.centerY.equalTo(self.badgeContainer);
    }];
    [self.playBadge mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.coverView).offset(-SCSpacingXS);
        make.bottom.equalTo(self.coverView).offset(-SCSpacingXS);
        make.size.mas_equalTo(CGSizeMake(30, 30));
    }];
    [self.playGlyph mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.playBadge).offset(1);
        make.centerY.equalTo(self.playBadge);
        make.size.mas_equalTo(CGSizeMake(12, 12));
    }];
}

@end
