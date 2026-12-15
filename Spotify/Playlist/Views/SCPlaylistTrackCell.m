#import "SCPlaylistTrackCell.h"
#import "SCAlbum.h"
#import "SCArtworkImageView.h"
#import "SCMusicStyle.h"

@interface SCPlaylistTrackCell ()

@property (nonatomic, strong) SCArtworkImageView *artwork;
@property (nonatomic, strong) UIView *playingOverlay;
@property (nonatomic, strong) UIImageView *playingIcon;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, strong) SCTrack *track;

@end

@implementation SCPlaylistTrackCell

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
    self.contentView.backgroundColor =
        highlighted ? [SCColor.surface colorWithAlphaComponent:0.85] : UIColor.clearColor;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.artwork cancelArtworkLoad];
    self.moreAction = nil;
}

#pragma mark - Public Methods

- (void)configureWithTrack:(SCTrack *)track {
    [self configureWithTrack:track current:NO playing:NO];
}

- (void)configureWithTrack:(SCTrack *)track current:(BOOL)current playing:(BOOL)playing {
    self.track = track;
    [self.artwork showURL:track.artworkURL placeholderName:track.artworkName];
    self.titleLabel.text = track.title;
    self.titleLabel.textColor = current ? SCColor.primaryGreen : SCColor.textPrimary;
    self.playingOverlay.hidden = !current;
    self.playingIcon.image =
        [SCIcon symbolNamed:(playing ? @"waveform" : @"pause.fill") pointSize:16 weight:UIImageSymbolWeightBold];

    NSMutableArray *labels = [NSMutableArray array];
    NSString *credits = track.artists.count ? track.subtitle : (track.artist.name ?: track.subtitle);
    if (credits.length) {
        [labels addObject:credits];
    }
    if (track.album.title.length) {
        [labels addObject:track.album.title];
    }
    self.artistLabel.text = [labels componentsJoinedByString:@" · "];
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", track.title, self.artistLabel.text ?: @""];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.artwork = [SCArtworkImageView new];
    self.artwork.contentMode = UIViewContentModeScaleAspectFill;
    self.artwork.clipsToBounds = YES;
    self.artwork.layer.cornerRadius = SCCornerRadiusSM;
    self.artwork.layer.borderWidth = 0.5;
    self.artwork.layer.borderColor = SCColor.hairline.CGColor;

    self.playingOverlay = [UIView new];
    self.playingOverlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.56];
    self.playingOverlay.hidden = YES;

    self.playingIcon = [UIImageView new];
    self.playingIcon.tintColor = SCColor.primaryGreen;
    self.playingIcon.contentMode = UIViewContentModeScaleAspectFit;
    [self.playingOverlay addSubview:self.playingIcon];
    [self.artwork addSubview:self.playingOverlay];

    self.titleLabel = [SCTypography labelWithFont:SCTypography.rowTitle color:SCColor.textPrimary lines:1];
    self.artistLabel = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:1];

    self.moreButton = [SCIcon iconButtonWithSymbol:@"ellipsis"
                                         pointSize:17
                                            weight:UIImageSymbolWeightMedium
                                         tintColor:SCColor.textSecondary
                                accessibilityLabel:@"More track options"];
    [self.moreButton addTarget:self action:@selector(showMore) forControlEvents:UIControlEventTouchUpInside];

    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityCustomActions = @[ [[UIAccessibilityCustomAction alloc] initWithName:@"More track options"
                                                                                    target:self
                                                                                  selector:@selector(showMore)] ];
    for (UIView *view in @[ self.artwork, self.titleLabel, self.artistLabel, self.moreButton ]) {
        [self.contentView addSubview:view];
    }
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.artwork mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.contentView).offset(SCSpacingLG);
        make.centerY.equalTo(self.contentView);
        make.size.mas_equalTo(CGSizeMake(48, 48));
    }];
    [self.playingOverlay mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.artwork);
    }];
    [self.playingIcon mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.playingOverlay);
    }];
    [self.moreButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.contentView).offset(-SCSpacingXS);
        make.centerY.equalTo(self.contentView);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [self.titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.artwork.mas_trailing).offset(SCSpacingSM);
        make.trailing.equalTo(self.moreButton.mas_leading).offset(-SCSpacingXXS);
        make.bottom.equalTo(self.contentView.mas_centerY).offset(-1);
    }];
    [self.artistLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.equalTo(self.titleLabel);
        make.top.equalTo(self.titleLabel.mas_bottom).offset(3);
    }];
}

#pragma mark - Actions

- (BOOL)showMore {
    if (self.moreAction && self.track) {
        self.moreAction(self.track);
        return YES;
    }
    return NO;
}

@end
