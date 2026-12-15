#import "SCAlbumHeaderView.h"
#import "SCArtworkImageView.h"
#import "SCPlayerStyle.h"

@interface SCAlbumHeaderView ()

@property (nonatomic, strong) UIView *artworkShadow;
@property (nonatomic, strong) SCArtworkImageView *art;
@property (nonatomic, strong) SCArtworkImageView *avatar;
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) UILabel *meta;
@property (nonatomic, assign) CGFloat topInset;

@end

@implementation SCAlbumHeaderView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _topInset = 98.0;
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.artworkShadow.layer.shadowPath =
        [UIBezierPath bezierPathWithRoundedRect:self.artworkShadow.bounds cornerRadius:SCCornerRadiusLG].CGPath;
    [CATransaction commit];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.art cancelArtworkLoad];
    [self.avatar cancelArtworkLoad];
}

#pragma mark - Public Methods

- (void)showAlbum:(SCAlbumDetailModel *)model {
    SCAlbum *album = model.album;
    NSString *cacheKey = album.artworkURL.absoluteString ?: (album.artworkName ?: album.identifier);
    __weak typeof(self) weakSelf = self;
    [self.art showURL:album.artworkURL
        placeholderName:album.artworkName
             completion:^(UIImage *image) {
                 if (weakSelf.artworkLoaded) {
                     weakSelf.artworkLoaded(image, cacheKey);
                 }
             }];
    [self.avatar showURL:album.artist.artworkURL placeholderName:album.artist.artworkName];
    self.name.text = album.title;
    self.meta.text = model.releaseInfo;
    [self.artistButton setTitle:album.artist.name forState:UIControlStateNormal];
    self.artistButton.enabled = album.artist != nil;
}

- (void)updateTopInset:(CGFloat)topInset {
    CGFloat clamped = MAX(56.0, topInset);
    if (fabs(clamped - self.topInset) < 0.5) {
        return;
    }
    self.topInset = clamped;
    [self.artworkShadow mas_updateConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.contentView).offset(self.topInset + SCSpacingXS);
    }];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.artworkShadow = [UIView new];
    self.artworkShadow.layer.shadowColor = UIColor.blackColor.CGColor;
    self.artworkShadow.layer.shadowOpacity = 0.52;
    self.artworkShadow.layer.shadowRadius = 22;
    self.artworkShadow.layer.shadowOffset = CGSizeMake(0, 14);
    [self.artworkShadow setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                        forAxis:UILayoutConstraintAxisVertical];
    [self.artworkShadow setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                        forAxis:UILayoutConstraintAxisHorizontal];

    self.art = [SCArtworkImageView new];
    self.art.thumbnailSide = 280;
    self.art.contentMode = UIViewContentModeScaleAspectFill;
    self.art.clipsToBounds = YES;
    self.art.layer.cornerRadius = SCCornerRadiusLG;
    self.art.layer.borderWidth = 0.5;
    self.art.layer.borderColor = SCColor.glassBorder.CGColor;
    [self.artworkShadow addSubview:self.art];

    self.avatar = [SCArtworkImageView new];
    self.avatar.contentMode = UIViewContentModeScaleAspectFill;
    self.avatar.clipsToBounds = YES;
    self.avatar.layer.cornerRadius = 13;
    self.avatar.layer.borderWidth = 0.5;
    self.avatar.layer.borderColor = SCColor.hairline.CGColor;

    self.name = [SCTypography labelWithFont:SCTypography.detailTitle color:SCColor.textPrimary lines:2];
    self.meta = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:1];
    [self.name setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    [self.meta setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];

    _artistButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.artistButton.tintColor = SCColor.textPrimary;
    self.artistButton.titleLabel.font = [SCTypography scaledFontOfSize:15 weight:UIFontWeightSemibold];
    self.artistButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    self.artistButton.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    [self.contentView addSubview:self.artworkShadow];
    [self.contentView addSubview:self.name];
    [self.contentView addSubview:self.avatar];
    [self.contentView addSubview:self.artistButton];
    [self.contentView addSubview:self.meta];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.meta mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.contentView).offset(SCSpacingLG);
        make.trailing.equalTo(self.contentView).offset(-SCSpacingLG);
        make.bottom.equalTo(self.contentView).offset(-SCSpacingXS);
    }];
    [self.artistButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.bottom.equalTo(self.meta.mas_top).offset(-2);
        make.height.mas_equalTo(36);
        make.leading.equalTo(self.avatar.mas_trailing).offset(SCSpacingXS);
        make.trailing.equalTo(self.meta);
    }];
    [self.avatar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.meta);
        make.centerY.equalTo(self.artistButton);
        make.size.mas_equalTo(CGSizeMake(26, 26));
    }];
    [self.name mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.equalTo(self.meta);
        make.bottom.equalTo(self.artistButton.mas_top).offset(-4);
    }];
    [self.artworkShadow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.contentView).offset(self.topInset + SCSpacingXS);
        make.centerX.equalTo(self.contentView);
        make.bottom.equalTo(self.name.mas_top).offset(-SCSpacingLG);
        make.width.equalTo(self.artworkShadow.mas_height);
        make.width.lessThanOrEqualTo(self.contentView.mas_width).offset(-48);
    }];
    [self.art mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.artworkShadow);
    }];
}

@end
