#import "SCNumberedTrackCell.h"
#import "SCArtworkImageView.h"
#import "SCPlayerStyle.h"

@interface SCNumberedTrackCell ()

@property (nonatomic, strong) SCTrack *track;
@property (nonatomic, strong) UIView *rankSlot;
@property (nonatomic, strong) UILabel *rank;
@property (nonatomic, strong) UIImageView *playingIcon;
@property (nonatomic, strong) SCArtworkImageView *art;
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) UILabel *artist;
@property (nonatomic, strong) UIStackView *row;

@end

@implementation SCNumberedTrackCell

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.art cancelArtworkLoad];
    self.moreAction = nil;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.contentView.backgroundColor =
        highlighted ? [SCColor.surface colorWithAlphaComponent:0.85] : UIColor.clearColor;
}

#pragma mark - Public Methods

- (void)showTrack:(SCTrack *)track
           number:(NSUInteger)number
          artwork:(BOOL)artwork
          current:(BOOL)current
          playing:(BOOL)playing {
    self.track = track;
    self.rank.text = @(number).stringValue;
    self.rank.hidden = current;
    self.playingIcon.hidden = !current;
    self.playingIcon.image =
        [SCIcon symbolNamed:(playing ? @"waveform" : @"pause.fill") pointSize:14 weight:UIImageSymbolWeightSemibold];

    self.art.hidden = !artwork;
    if (artwork) {
        [self.art showURL:track.artworkURL placeholderName:track.artworkName];
    } else {
        [self.art cancelArtworkLoad];
        self.art.image = nil;
    }
    self.name.text = track.title;
    self.artist.text = track.artist.name ?: track.subtitle;
    self.name.textColor = current ? SCColor.primaryGreen : SCColor.textPrimary;
    self.moreButton.accessibilityLabel = [@"More options for " stringByAppendingString:track.title];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.contentView.layer.cornerRadius = SCCornerRadiusMD;

    self.rankSlot = [UIView new];
    self.rank = [SCTypography labelWithFont:[UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium]
                                      color:SCColor.textTertiary
                                      lines:1];
    self.rank.textAlignment = NSTextAlignmentCenter;

    self.playingIcon = [UIImageView new];
    self.playingIcon.tintColor = SCColor.primaryGreen;
    self.playingIcon.contentMode = UIViewContentModeScaleAspectFit;
    self.playingIcon.hidden = YES;

    [self.rankSlot addSubview:self.rank];
    [self.rankSlot addSubview:self.playingIcon];

    self.art = [SCArtworkImageView new];
    self.art.contentMode = UIViewContentModeScaleAspectFill;
    self.art.clipsToBounds = YES;
    self.art.layer.cornerRadius = SCCornerRadiusSM;
    self.art.layer.borderWidth = 0.5;
    self.art.layer.borderColor = SCColor.hairline.CGColor;

    self.name = [SCTypography labelWithFont:SCTypography.rowTitle color:SCColor.textPrimary lines:1];
    self.artist = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:1];

    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[ self.name, self.artist ]];
    text.axis = UILayoutConstraintAxisVertical;
    text.spacing = 3;

    _moreButton = [SCIcon iconButtonWithSymbol:@"ellipsis"
                                     pointSize:17
                                        weight:UIImageSymbolWeightMedium
                                     tintColor:SCColor.textSecondary
                            accessibilityLabel:@"More track options"];
    [self.moreButton addTarget:self action:@selector(showMore) forControlEvents:UIControlEventTouchUpInside];

    self.row = [[UIStackView alloc] initWithArrangedSubviews:@[ self.rankSlot, self.art, text, self.moreButton ]];
    self.row.spacing = SCSpacingSM;
    self.row.alignment = UIStackViewAlignmentCenter;
    [self.contentView addSubview:self.row];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.row mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.contentView);
    }];
    [self.rankSlot mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(24, 24));
    }];
    [self.rank mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.rankSlot);
    }];
    [self.playingIcon mas_makeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.rankSlot);
    }];
    [self.art mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(46);
        make.width.mas_equalTo(46).priority(999);
    }];
    [self.moreButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
}

#pragma mark - Actions

- (void)showMore {
    if (self.moreAction && self.track) {
        self.moreAction(self.track);
    }
}

@end
