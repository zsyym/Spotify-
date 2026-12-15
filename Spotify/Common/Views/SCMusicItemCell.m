#import "SCMusicItemCell.h"
#import "SCArtworkImageView.h"
#import "SCMusicStyle.h"

@interface SCMusicItemCell ()

@property (nonatomic, strong) SCArtworkImageView *art;
@property (nonatomic, strong) UIImageView *playingIndicator;
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) UIStackView *titleRow;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIButton *more;
@property (nonatomic, strong) id<SCMusicItem> item;
@property (nonatomic, assign) BOOL grid;
@property (nonatomic, assign) CGFloat lastCornerWidth;

@end

@implementation SCMusicItemCell

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (self.grid) {
        [SCAnimation animatePressOnView:self.contentView pressed:highlighted];
    } else {
        self.contentView.backgroundColor =
            highlighted ? [SCColor.surface colorWithAlphaComponent:0.85] : UIColor.clearColor;
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.art.bounds);
    if (width > 0 && fabs(width - self.lastCornerWidth) > 0.5) {
        self.lastCornerWidth = width;
        [self applyArtworkCornerRadiusForWidth:width];
    }
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.art cancelArtworkLoad];
    self.moreAction = nil;
    self.contentView.transform = CGAffineTransformIdentity;
    self.contentView.alpha = 1.0;
    self.contentView.backgroundColor = UIColor.clearColor;
}

#pragma mark - Public Methods

- (void)showItem:(id<SCMusicItem>)item detail:(NSString *)detail grid:(BOOL)grid {
    [self showItem:item detail:detail grid:grid current:NO playing:NO];
}

- (void)showItem:(id<SCMusicItem>)item
          detail:(NSString *)detail
            grid:(BOOL)grid
         current:(BOOL)current
         playing:(BOOL)playing {
    self.item = item;
    NSURL *url = [(NSObject *)item respondsToSelector:@selector(artworkURL)] ? item.artworkURL : nil;
    self.art.thumbnailSide = grid ? 220 : 64;
    [self.art showURL:url placeholderName:item.artworkName];
    self.name.text = item.title;
    self.name.textColor = current ? SCColor.primaryGreen : SCColor.textPrimary;
    self.detailLabel.text = detail;
    self.playingIndicator.hidden = !current || grid;
    self.playingIndicator.image =
        [SCIcon symbolNamed:(playing ? @"waveform" : @"pause.fill") pointSize:12 weight:UIImageSymbolWeightSemibold];
    self.more.accessibilityLabel = [@"Options for " stringByAppendingString:item.title];

    BOOL isArtist = [(NSObject *)item isKindOfClass:SCArtist.class];
    NSTextAlignment align = (grid && isArtist) ? NSTextAlignmentCenter : NSTextAlignmentNatural;
    self.name.textAlignment = align;
    self.detailLabel.textAlignment = align;

    if (self.grid != grid) {
        self.grid = grid;
        self.lastCornerWidth = 0;
        [self setupConstraints];
    }
    self.more.hidden = grid;
    CGFloat width = CGRectGetWidth(self.art.bounds);
    if (width > 0) {
        [self applyArtworkCornerRadiusForWidth:width];
    } else {
        self.lastCornerWidth = 0;
        [self setNeedsLayout];
    }
}

#pragma mark - UI Setup

- (void)setupUI {
    self.contentView.layer.cornerRadius = SCCornerRadiusMD;

    self.art = [SCArtworkImageView new];
    self.art.contentMode = UIViewContentModeScaleAspectFill;
    self.art.layer.borderWidth = 0.5;
    self.art.layer.borderColor = SCColor.hairline.CGColor;
    self.art.clipsToBounds = YES;

    self.playingIndicator = [UIImageView new];
    self.playingIndicator.tintColor = SCColor.primaryGreen;
    self.playingIndicator.contentMode = UIViewContentModeScaleAspectFit;
    self.playingIndicator.hidden = YES;
    [self.playingIndicator setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.playingIndicator setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                           forAxis:UILayoutConstraintAxisHorizontal];

    self.name = [SCTypography labelWithFont:SCTypography.rowTitle color:SCColor.textPrimary lines:1];
    self.detailLabel = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:1];

    self.titleRow = [[UIStackView alloc] initWithArrangedSubviews:@[ self.playingIndicator, self.name ]];
    self.titleRow.alignment = UIStackViewAlignmentCenter;
    self.titleRow.spacing = 6;

    self.more = [SCIcon iconButtonWithSymbol:@"ellipsis"
                                   pointSize:17
                                      weight:UIImageSymbolWeightMedium
                                   tintColor:SCColor.textSecondary
                          accessibilityLabel:@"More options"];
    [self.more addTarget:self action:@selector(options) forControlEvents:UIControlEventTouchUpInside];

    for (UIView *view in @[ self.art, self.titleRow, self.detailLabel, self.more ]) {
        [self.contentView addSubview:view];
    }
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.more mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.trailing.centerY.equalTo(self.contentView);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [self.art mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.height.equalTo(self.art.mas_width);
        if (self.grid) {
            make.top.leading.trailing.equalTo(self.contentView);
        } else {
            make.leading.equalTo(self.contentView).offset(SCSpacingXXS);
            make.centerY.equalTo(self.contentView);
            make.width.mas_equalTo(52);
        }
    }];
    [self.titleRow mas_remakeConstraints:^(MASConstraintMaker *make) {
        if (self.grid) {
            make.top.equalTo(self.art.mas_bottom).offset(SCSpacingXS);
            make.leading.trailing.equalTo(self.contentView);
        } else {
            make.leading.equalTo(self.art.mas_trailing).offset(SCSpacingSM);
            make.trailing.equalTo(self.more.mas_leading).offset(-SCSpacingXXS);
            make.bottom.equalTo(self.contentView.mas_centerY).offset(-1);
        }
    }];
    [self.detailLabel mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.equalTo(self.titleRow);
        make.top.equalTo(self.titleRow.mas_bottom).offset(3);
    }];
}

#pragma mark - Actions

- (void)options {
    if (self.moreAction && self.item) {
        self.moreAction(self.item);
    }
}

#pragma mark - Private Methods

- (void)applyArtworkCornerRadiusForWidth:(CGFloat)width {
    BOOL isArtist = [(NSObject *)self.item isKindOfClass:SCArtist.class];
    self.art.layer.cornerRadius = isArtist ? width * 0.5 : (self.grid ? SCCornerRadiusMD : SCCornerRadiusSM);
}

@end
