#import "SCTrackCell.h"
#import "SCArtworkImageView.h"
#import "SCMusicStyle.h"

@interface SCTrackCell ()

@property (nonatomic, strong) SCTrack *track;
@property (nonatomic, strong) SCArtworkImageView *coverView;
@property (nonatomic, strong) UIImageView *playingIndicator;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UIStackView *titleRow;
@property (nonatomic, strong) UIStackView *textStack;
@property (nonatomic, strong) UIButton *moreButton;

@end

@implementation SCTrackCell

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
    self.moreAction = nil;
}

#pragma mark - Public Methods

- (void)configureWithTrack:(SCTrack *)track {
    [self configureWithTrack:track current:NO playing:NO];
}

- (void)configureWithTrack:(SCTrack *)track current:(BOOL)current playing:(BOOL)playing {
    self.track = track;
    [self.coverView showURL:track.artworkURL placeholderName:track.artworkName];
    self.titleLabel.text = track.title;
    self.titleLabel.textColor = current ? SCColor.primaryGreen : SCColor.textPrimary;
    self.artistLabel.text = track.artist.name ?: track.subtitle;
    self.playingIndicator.hidden = !current;
    self.playingIndicator.image =
        [SCIcon symbolNamed:(playing ? @"waveform" : @"pause.fill") pointSize:12 weight:UIImageSymbolWeightSemibold];
    self.moreButton.accessibilityLabel = [NSString stringWithFormat:@"More options for %@", track.title];
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", track.title, self.artistLabel.text ?: @""];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.contentView.backgroundColor =
        highlighted ? [SCColor.surface colorWithAlphaComponent:0.85] : UIColor.clearColor;
}

#pragma mark - UI Setup

- (void)setupUI {
    self.contentView.layer.cornerRadius = SCCornerRadiusMD;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;

    self.coverView = [SCArtworkImageView new];
    self.coverView.contentMode = UIViewContentModeScaleAspectFill;
    self.coverView.layer.cornerRadius = SCCornerRadiusSM;
    self.coverView.layer.borderWidth = 0.5;
    self.coverView.layer.borderColor = SCColor.hairline.CGColor;
    self.coverView.clipsToBounds = YES;

    self.playingIndicator = [UIImageView new];
    self.playingIndicator.tintColor = SCColor.primaryGreen;
    self.playingIndicator.contentMode = UIViewContentModeScaleAspectFit;
    self.playingIndicator.hidden = YES;
    [self.playingIndicator setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.playingIndicator setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                           forAxis:UILayoutConstraintAxisHorizontal];

    self.titleLabel = [SCTypography labelWithFont:SCTypography.rowTitle color:SCColor.textPrimary lines:1];
    self.artistLabel = [SCTypography labelWithFont:SCTypography.caption color:SCColor.textSecondary lines:1];

    self.titleRow = [[UIStackView alloc] initWithArrangedSubviews:@[ self.playingIndicator, self.titleLabel ]];
    self.titleRow.alignment = UIStackViewAlignmentCenter;
    self.titleRow.spacing = 6;

    self.textStack = [[UIStackView alloc] initWithArrangedSubviews:@[ self.titleRow, self.artistLabel ]];
    self.textStack.axis = UILayoutConstraintAxisVertical;
    self.textStack.spacing = 3;

    self.moreButton = [SCIcon iconButtonWithSymbol:@"ellipsis"
                                         pointSize:17
                                            weight:UIImageSymbolWeightMedium
                                         tintColor:SCColor.textSecondary
                                accessibilityLabel:@"More track options"];
    [self.moreButton addTarget:self action:@selector(showMore) forControlEvents:UIControlEventTouchUpInside];

    [self.contentView addSubview:self.coverView];
    [self.contentView addSubview:self.textStack];
    [self.contentView addSubview:self.moreButton];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.coverView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.contentView).offset(SCSpacingXXS);
        make.centerY.equalTo(self.contentView);
        make.size.mas_equalTo(CGSizeMake(48, 48));
    }];
    [self.moreButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.contentView);
        make.centerY.equalTo(self.contentView);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [self.textStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.coverView.mas_trailing).offset(SCSpacingSM);
        make.trailing.equalTo(self.moreButton.mas_leading).offset(-SCSpacingXS);
        make.centerY.equalTo(self.contentView);
    }];
}

#pragma mark - Actions

- (void)showMore {
    if (self.moreAction && self.track) {
        self.moreAction(self.track);
    }
}

@end
