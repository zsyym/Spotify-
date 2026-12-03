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
@property (nonatomic, strong) UIButton *libraryButton;
@property (nonatomic, strong) UIButton *queueButton;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, strong) UIStackView *actionsStack;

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
    self.libraryAction = nil;
    self.queueAction = nil;
    self.moreAction = nil;
}

#pragma mark - Public Methods

- (void)configureWithTrack:(SCTrack *)track {
    [self configureWithTrack:track current:NO playing:NO saved:NO];
}

- (void)configureWithTrack:(SCTrack *)track current:(BOOL)current playing:(BOOL)playing {
    [self configureWithTrack:track current:current playing:playing saved:NO];
}

- (void)configureWithTrack:(SCTrack *)track current:(BOOL)current playing:(BOOL)playing saved:(BOOL)saved {
    self.track = track;
    [self.coverView showURL:track.artworkURL placeholderName:track.artworkName];
    self.titleLabel.text = track.title;
    self.titleLabel.textColor = current ? SCColor.primaryGreen : SCColor.textPrimary;
    self.artistLabel.text = track.artist.name ?: track.subtitle;
    self.playingIndicator.hidden = !current;
    self.playingIndicator.image =
        [SCIcon symbolNamed:(playing ? @"waveform" : @"pause.fill") pointSize:12 weight:UIImageSymbolWeightSemibold];

    [SCIcon setSymbol:(saved ? @"checkmark.circle.fill" : @"plus.circle")
                  onButton:self.libraryButton
        accessibilityLabel:(saved ? @"Remove from library" : @"Add to library")animated:NO];
    self.libraryButton.tintColor = saved ? SCColor.primaryGreen : SCColor.textSecondary;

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
    self.coverView.thumbnailSide = 96;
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

    self.libraryButton = [SCIcon iconButtonWithSymbol:@"plus.circle"
                                            pointSize:17
                                               weight:UIImageSymbolWeightMedium
                                            tintColor:SCColor.textSecondary
                                   accessibilityLabel:@"Add to library"];
    [self.libraryButton addTarget:self action:@selector(toggleLibrary) forControlEvents:UIControlEventTouchUpInside];

    self.queueButton = [SCIcon iconButtonWithSymbol:@"text.badge.plus"
                                          pointSize:16
                                             weight:UIImageSymbolWeightMedium
                                          tintColor:SCColor.textSecondary
                                 accessibilityLabel:@"Add to queue"];
    [self.queueButton addTarget:self action:@selector(addToQueue) forControlEvents:UIControlEventTouchUpInside];

    self.moreButton = [SCIcon iconButtonWithSymbol:@"ellipsis"
                                         pointSize:16
                                            weight:UIImageSymbolWeightMedium
                                         tintColor:SCColor.textSecondary
                                accessibilityLabel:@"More track options"];
    [self.moreButton addTarget:self action:@selector(showMore) forControlEvents:UIControlEventTouchUpInside];

    self.actionsStack =
        [[UIStackView alloc] initWithArrangedSubviews:@[ self.libraryButton, self.queueButton, self.moreButton ]];
    self.actionsStack.alignment = UIStackViewAlignmentCenter;
    self.actionsStack.spacing = 2;

    [self.contentView addSubview:self.coverView];
    [self.contentView addSubview:self.textStack];
    [self.contentView addSubview:self.actionsStack];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.coverView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.contentView).offset(SCSpacingXXS);
        make.centerY.equalTo(self.contentView);
        make.size.mas_equalTo(CGSizeMake(48, 48));
    }];
    [self.actionsStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.trailing.equalTo(self.contentView);
        make.centerY.equalTo(self.contentView);
    }];
    for (UIButton *button in @[ self.libraryButton, self.queueButton, self.moreButton ]) {
        [button mas_makeConstraints:^(MASConstraintMaker *make) {
            make.size.mas_equalTo(CGSizeMake(34, 40));
        }];
    }
    [self.textStack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.leading.equalTo(self.coverView.mas_trailing).offset(SCSpacingSM);
        make.trailing.equalTo(self.actionsStack.mas_leading).offset(-SCSpacingXXS);
        make.centerY.equalTo(self.contentView);
    }];
}

#pragma mark - Actions

- (void)toggleLibrary {
    [SCAnimation impactLight];
    [SCAnimation animatePopOnView:self.libraryButton];
    if (self.libraryAction && self.track) {
        self.libraryAction(self.track);
    }
}

- (void)addToQueue {
    [SCAnimation impactLight];
    [SCAnimation animatePopOnView:self.queueButton];
    if (self.queueAction && self.track) {
        self.queueAction(self.track);
    }
}

- (void)showMore {
    if (self.moreAction && self.track) {
        self.moreAction(self.track);
    }
}

@end
