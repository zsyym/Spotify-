#import "SCPlaylistCardView.h"
#import "SCAlbum.h"
#import "SCArtworkImageView.h"
#import "SCMusicStyle.h"
#import "SCPlaylist.h"

@interface SCPlaylistCardView ()

@property (nonatomic, strong) UIView *artworkFrame;
@property (nonatomic, strong) SCArtworkImageView *coverView;
@property (nonatomic, strong) UIView *playBadge;
@property (nonatomic, strong) UIImageView *playBadgeIcon;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;

@end

@implementation SCPlaylistCardView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) {
        return nil;
    }
    [self setupUI];
    [self setupConstraints];
    return self;
}

#pragma mark - Public Methods

- (void)configureWithItem:(id<SCMusicItem>)item showsSubtitle:(BOOL)showsSubtitle {
    [self configureWithItem:item showsSubtitle:showsSubtitle featured:NO];
}

- (void)configureWithItem:(id<SCMusicItem>)item showsSubtitle:(BOOL)showsSubtitle featured:(BOOL)featured {
    NSURL *url = [(NSObject *)item respondsToSelector:@selector(artworkURL)] ? item.artworkURL : nil;
    [self.coverView showURL:url placeholderName:item.artworkName];
    self.titleLabel.text = item.title;
    self.titleLabel.font =
        featured ? [SCTypography scaledFontOfSize:15 weight:UIFontWeightSemibold] : SCTypography.cardTitle;
    NSString *subtitleText = @"";
    if (showsSubtitle) {
        subtitleText = item.subtitle ?: @"";
    } else if ([(NSObject *)item isKindOfClass:SCAlbum.class]) {
        SCAlbum *album = (SCAlbum *)item;
        subtitleText = album.releaseYear > 0
                           ? [NSString stringWithFormat:@"%@ · %ld", album.subtitle ?: @"", (long)album.releaseYear]
                           : (album.subtitle ?: @"");
    }
    self.subtitleLabel.text = subtitleText;
    self.subtitleLabel.hidden = subtitleText.length == 0;
    self.playBadge.hidden = !featured;
    self.coverView.layer.cornerRadius = featured ? SCCornerRadiusLG : SCCornerRadiusMD;
    self.artworkFrame.layer.cornerRadius = self.coverView.layer.cornerRadius;
    self.accessibilityLabel =
        subtitleText.length ? [NSString stringWithFormat:@"%@, %@", item.title, subtitleText] : item.title;
}

- (void)cancelArtworkLoad {
    [self.coverView cancelArtworkLoad];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;

    self.artworkFrame = [UIView new];
    self.artworkFrame.backgroundColor = SCColor.surface;
    self.artworkFrame.layer.cornerRadius = SCCornerRadiusMD;
    self.artworkFrame.layer.borderWidth = 0.5;
    self.artworkFrame.layer.borderColor = SCColor.hairline.CGColor;
    self.artworkFrame.clipsToBounds = YES;

    self.coverView = [SCArtworkImageView new];
    self.coverView.thumbnailSide = 200;
    self.coverView.contentMode = UIViewContentModeScaleAspectFill;
    self.coverView.clipsToBounds = YES;
    self.coverView.layer.cornerRadius = SCCornerRadiusMD;
    [self.artworkFrame addSubview:self.coverView];

    self.playBadge = [UIView new];
    self.playBadge.backgroundColor = [SCColor.primaryGreen colorWithAlphaComponent:0.94];
    self.playBadge.layer.cornerRadius = 17;
    self.playBadge.hidden = YES;
    self.playBadgeIcon = [[UIImageView alloc] initWithImage:[SCIcon symbolNamed:@"play.fill"
                                                                      pointSize:13
                                                                         weight:UIImageSymbolWeightBold]];
    self.playBadgeIcon.tintColor = SCColor.deepBackground;
    self.playBadgeIcon.contentMode = UIViewContentModeScaleAspectFit;
    [self.playBadge addSubview:self.playBadgeIcon];
    [self.artworkFrame addSubview:self.playBadge];

    self.titleLabel = [SCTypography labelWithFont:SCTypography.cardTitle color:SCColor.textPrimary lines:2];
    self.subtitleLabel = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:2];

    [self addSubview:self.artworkFrame];
    [self addSubview:self.titleLabel];
    [self addSubview:self.subtitleLabel];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.artworkFrame mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.leading.trailing.equalTo(self);
        make.height.equalTo(self.artworkFrame.mas_width);
    }];
    [self.coverView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.artworkFrame);
    }];
    [self.playBadge mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.bottom.equalTo(self.artworkFrame).offset(-10);
        make.size.mas_equalTo(CGSizeMake(34, 34));
    }];
    [self.playBadgeIcon mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.playBadge).offset(1);
        make.centerY.equalTo(self.playBadge);
    }];
    [self.titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.artworkFrame.mas_bottom).offset(SCSpacingXS + 2);
        make.leading.trailing.equalTo(self);
    }];
    [self.subtitleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.titleLabel.mas_bottom).offset(3);
        make.leading.trailing.equalTo(self);
        make.bottom.lessThanOrEqualTo(self);
    }];
}

@end
