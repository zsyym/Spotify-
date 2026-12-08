#import "SCPlaybackQueueCell.h"
#import "SCArtworkImageView.h"
#import "SCPlayerStyle.h"

@interface SCPlaybackQueueCell ()

@property (nonatomic, strong) SCPlaybackTrack *track;
@property (nonatomic, strong) UIView *cardSurface;
@property (nonatomic, strong) SCArtworkImageView *artwork;
@property (nonatomic, strong) UIView *playingOverlay;
@property (nonatomic, strong) UIImageView *currentIcon;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UIButton *moreButton;

@end

@implementation SCPlaybackQueueCell

#pragma mark - Lifecycle

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier])) {
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.artwork cancelArtworkLoad];
    self.moreAction = nil;
}

#pragma mark - Public Methods

- (void)configureWithTrack:(SCPlaybackTrack *)track current:(BOOL)current {
    self.track = track;
    [self.artwork showURL:track.artworkURL placeholderName:track.artworkName];
    self.titleLabel.text = track.title;
    self.artistLabel.text = track.displaySubtitle;
    self.titleLabel.textColor = current ? SCColor.primaryGreen : SCColor.textPrimary;
    self.playingOverlay.hidden = !current;
    self.cardSurface.backgroundColor = current ? SCColor.surface : UIColor.clearColor;
    self.cardSurface.layer.borderColor =
        current ? [SCColor.primaryGreen colorWithAlphaComponent:0.28].CGColor : UIColor.clearColor.CGColor;
    self.cardSurface.layer.borderWidth = current ? 0.75 : 0.0;
    self.moreButton.accessibilityLabel = [NSString stringWithFormat:@"More options for %@", track.title];
}

- (void)renderPlaybackState:(SCPlaybackSnapshot *)state {
    NSString *symbol = state.playing ? @"waveform" : @"pause.fill";
    if (state.state == SCPlaybackPreparing || state.state == SCPlaybackResolving || state.state == SCPlaybackBuffering)
        symbol = @"hourglass";
    if (state.state == SCPlaybackFailed)
        symbol = @"exclamationmark";
    self.currentIcon.image = [SCIcon symbolNamed:symbol pointSize:16 weight:UIImageSymbolWeightBold];
    self.accessibilityValue = state.statusMessage ?: (state.playing ? @"Playing" : @"Paused");
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = UIColor.clearColor;
    self.selectionStyle = UITableViewCellSelectionStyleNone;

    self.cardSurface = [UIView new];
    self.cardSurface.layer.cornerRadius = SCCornerRadiusMD;

    self.artwork = [SCArtworkImageView new];
    self.artwork.layer.cornerRadius = SCCornerRadiusSM;
    self.artwork.layer.borderWidth = 0.5;
    self.artwork.layer.borderColor = SCColor.hairline.CGColor;
    self.artwork.clipsToBounds = YES;
    self.artwork.contentMode = UIViewContentModeScaleAspectFill;

    self.playingOverlay = [UIView new];
    self.playingOverlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.54];
    self.playingOverlay.hidden = YES;

    self.currentIcon = [[UIImageView alloc] initWithImage:[SCIcon symbolNamed:@"waveform"
                                                                    pointSize:16
                                                                       weight:UIImageSymbolWeightBold]];
    self.currentIcon.contentMode = UIViewContentModeScaleAspectFit;
    self.currentIcon.tintColor = SCColor.primaryGreen;
    [self.playingOverlay addSubview:self.currentIcon];
    [self.artwork addSubview:self.playingOverlay];

    self.titleLabel = [SCTypography labelWithFont:SCTypography.rowTitle color:SCColor.textPrimary lines:1];
    self.artistLabel = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:1];

    self.moreButton = [SCIcon iconButtonWithSymbol:@"ellipsis"
                                         pointSize:17
                                            weight:UIImageSymbolWeightMedium
                                         tintColor:SCColor.textSecondary
                                accessibilityLabel:@"More options"];
    [self.moreButton addTarget:self action:@selector(showMore) forControlEvents:UIControlEventTouchUpInside];

    [self.contentView addSubview:self.cardSurface];
    for (UIView *view in @[ self.artwork, self.titleLabel, self.artistLabel, self.moreButton ]) {
        [self.cardSurface addSubview:view];
    }
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.cardSurface mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.contentView).offset(3);
        make.bottom.equalTo(self.contentView).offset(-3);
        make.leading.equalTo(self.contentView).offset(SCSpacingMD);
        make.trailing.equalTo(self.contentView).offset(-SCSpacingMD);
    }];
    [self.artwork mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.cardSurface).offset(SCSpacingXS);
        make.centerY.equalTo(self.cardSurface);
        make.top.greaterThanOrEqualTo(self.cardSurface).offset(SCSpacingXS);
        make.bottom.lessThanOrEqualTo(self.cardSurface).offset(-SCSpacingXS);
        make.size.mas_equalTo(CGSizeMake(46, 46));
    }];
    [self.playingOverlay mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.artwork);
    }];
    [self.currentIcon mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.playingOverlay);
    }];
    [self.moreButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.cardSurface).offset(-2);
        make.centerY.equalTo(self.cardSurface);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [self.titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.artwork.mas_trailing).offset(SCSpacingSM);
        make.trailing.equalTo(self.moreButton.mas_leading).offset(-SCSpacingXXS);
        make.bottom.equalTo(self.cardSurface.mas_centerY).offset(-1);
    }];
    [self.artistLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.trailing.equalTo(self.titleLabel);
        make.top.equalTo(self.titleLabel.mas_bottom).offset(3);
    }];
}

#pragma mark - Actions

- (void)showMore {
    if (self.moreAction && self.track) {
        self.moreAction(self.track);
    }
}

@end
