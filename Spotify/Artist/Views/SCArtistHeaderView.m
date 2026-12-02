#import "SCArtistHeaderView.h"
#import "SCArtworkImageView.h"
#import "SCPlayerStyle.h"

@interface SCArtistHeaderView ()

@property (nonatomic, strong) SCArtworkImageView *hero;
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) CAGradientLayer *shade;

@end

@implementation SCArtistHeaderView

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
    self.shade.frame = self.hero.bounds;
    [CATransaction commit];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.hero cancelArtworkLoad];
}

#pragma mark - Public Methods

- (void)showArtist:(SCArtist *)artist {
    NSURL *heroURL = artist.backgroundURL ?: artist.artworkURL;
    NSString *cacheKey = heroURL.absoluteString ?: (artist.artworkName ?: artist.identifier);
    __weak typeof(self) weakSelf = self;
    [self.hero showURL:heroURL
        placeholderName:artist.artworkName
             completion:^(UIImage *image) {
                 if (weakSelf.artworkLoaded) {
                     weakSelf.artworkLoaded(image, cacheKey);
                 }
             }];
    self.name.text = artist.name;
}

#pragma mark - UI Setup

- (void)setupUI {
    self.hero = [SCArtworkImageView new];
    self.hero.thumbnailSide = MAX(UIScreen.mainScreen.bounds.size.width, UIScreen.mainScreen.bounds.size.height);
    self.hero.contentMode = UIViewContentModeScaleAspectFill;
    self.hero.clipsToBounds = YES;

    self.shade = [CAGradientLayer layer];
    self.shade.colors = @[
        (id)[UIColor colorWithWhite:0.0 alpha:0.32].CGColor,
        (id)UIColor.clearColor.CGColor,
        (id)[UIColor colorWithWhite:0.0 alpha:0.42].CGColor,
        (id)SCColor.background.CGColor
    ];
    self.shade.locations = @[ @0.0, @0.26, @0.68, @1.0 ];
    [self.hero.layer addSublayer:self.shade];

    self.name = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:38
                                                                    weight:UIFontWeightHeavy
                                                                 textStyle:UIFontTextStyleLargeTitle]
                                      color:SCColor.textPrimary
                                      lines:2];
    self.name.layer.shadowColor = UIColor.blackColor.CGColor;
    self.name.layer.shadowOpacity = 0.45;
    self.name.layer.shadowRadius = 10;
    self.name.layer.shadowOffset = CGSizeMake(0, 2);

    [self.contentView addSubview:self.hero];
    [self.contentView addSubview:self.name];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.hero mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.contentView);
    }];
    [self.name mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.contentView).offset(SCSpacingLG);
        make.trailing.equalTo(self.contentView).offset(-SCSpacingLG);
        make.bottom.equalTo(self.contentView).offset(-SCSpacingSM);
    }];
}

@end
