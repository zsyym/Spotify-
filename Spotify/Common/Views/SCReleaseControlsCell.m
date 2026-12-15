#import "SCReleaseControlsCell.h"
#import "SCPlayerStyle.h"

@interface SCReleaseControlsCell ()

@property (nonatomic, strong) UIView *shuffleDot;
@property (nonatomic, strong) UIView *playShadow;
@property (nonatomic, strong) UIStackView *row;

@end

@implementation SCReleaseControlsCell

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
    self.playShadow.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:self.playShadow.bounds].CGPath;
    [CATransaction commit];
}

#pragma mark - Public Methods

- (void)renderArtist:(BOOL)artist saved:(BOOL)saved playing:(BOOL)playing shuffle:(BOOL)shuffle enabled:(BOOL)enabled {
    self.download.hidden = artist;
    if (artist) {
        UIButtonConfiguration *follow = [UIButtonConfiguration plainButtonConfiguration];
        follow.contentInsets = NSDirectionalEdgeInsetsMake(8, 18, 8, 18);
        follow.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        follow.title = saved ? @"Following" : @"Follow";
        follow.baseForegroundColor = saved ? SCColor.primaryGreen : SCColor.textPrimary;
        follow.background.backgroundColor =
            saved ? [SCColor.primaryGreen colorWithAlphaComponent:0.14] : [UIColor colorWithWhite:1.0 alpha:0.08];
        follow.background.strokeColor =
            saved ? [SCColor.primaryGreen colorWithAlphaComponent:0.55] : [UIColor colorWithWhite:1.0 alpha:0.25];
        follow.background.strokeWidth = 1.0;
        follow.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *incoming) {
            NSMutableDictionary *attrs = incoming.mutableCopy;
            attrs[NSFontAttributeName] = [SCTypography scaledFontOfSize:14 weight:UIFontWeightSemibold];
            return attrs;
        };
        self.save.configuration = follow;
        self.save.accessibilityLabel = saved ? @"Unfollow artist" : @"Follow artist";
        [self.save mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.height.mas_equalTo(36);
        }];
    } else {
        UIButtonConfiguration *saveConfig = [UIButtonConfiguration plainButtonConfiguration];
        saveConfig.image =
            [SCIcon symbolNamed:(saved ? @"checkmark" : @"plus") pointSize:16 weight:UIImageSymbolWeightSemibold];
        saveConfig.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        saveConfig.baseForegroundColor = saved ? SCColor.primaryGreen : SCColor.textPrimary;
        saveConfig.background.backgroundColor =
            saved ? [SCColor.primaryGreen colorWithAlphaComponent:0.16] : [UIColor colorWithWhite:1.0 alpha:0.08];
        saveConfig.background.strokeColor =
            saved ? [SCColor.primaryGreen colorWithAlphaComponent:0.40] : SCColor.hairline;
        saveConfig.background.strokeWidth = 0.75;
        saveConfig.contentInsets = NSDirectionalEdgeInsetsZero;
        self.save.configuration = saveConfig;
        self.save.accessibilityLabel = saved ? @"Remove album" : @"Save album";
        [self.save mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.size.mas_equalTo(CGSizeMake(40, 40));
        }];
    }

    self.shuffle.tintColor = shuffle ? SCColor.primaryGreen : SCColor.textSecondary;
    self.shuffleDot.hidden = !shuffle;
    self.shuffle.enabled = enabled;
    self.play.enabled = enabled;
    self.playShadow.alpha = enabled ? 1.0 : 0.45;
    [SCIcon setSymbol:(playing ? @"pause.fill" : @"play.fill")
                  onButton:self.play
        accessibilityLabel:(playing ? @"Pause" : @"Play")animated:YES];
}

#pragma mark - UI Setup

- (void)setupUI {
    _save = [UIButton buttonWithType:UIButtonTypeSystem];
    _download = [SCIcon glassCircleButtonWithSymbol:@"arrow.down" pointSize:16 accessibilityLabel:@"Download"];
    _more = [SCIcon glassCircleButtonWithSymbol:@"ellipsis" pointSize:16 accessibilityLabel:@"More options"];
    _shuffle = [SCIcon iconButtonWithSymbol:@"shuffle"
                                  pointSize:19
                                     weight:UIImageSymbolWeightMedium
                                  tintColor:SCColor.textSecondary
                         accessibilityLabel:@"Shuffle"];

    self.shuffleDot = [UIView new];
    self.shuffleDot.backgroundColor = SCColor.primaryGreen;
    self.shuffleDot.layer.cornerRadius = 2;
    self.shuffleDot.hidden = YES;

    self.playShadow = [UIView new];
    self.playShadow.layer.shadowColor = SCColor.primaryGreen.CGColor;
    self.playShadow.layer.shadowOpacity = 0.34;
    self.playShadow.layer.shadowRadius = 14;
    self.playShadow.layer.shadowOffset = CGSizeMake(0, 6);

    _play = [SCIcon iconButtonWithSymbol:@"play.fill"
                               pointSize:22
                                  weight:UIImageSymbolWeightBold
                               tintColor:SCColor.deepBackground
                      accessibilityLabel:@"Play"];
    self.play.backgroundColor = SCColor.primaryGreen;
    self.play.layer.cornerRadius = 27;
    [self.playShadow addSubview:self.play];

    self.row = [[UIStackView alloc]
        initWithArrangedSubviews:@[ self.save, self.download, self.more, [UIView new], self.shuffle, self.playShadow ]];
    self.row.alignment = UIStackViewAlignmentCenter;
    self.row.spacing = SCSpacingSM;
    [self.contentView addSubview:self.row];
    [self.contentView addSubview:self.shuffleDot];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.row mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.contentView);
    }];
    [self.playShadow mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(54, 54));
    }];
    [self.play mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.playShadow);
    }];
    for (UIButton *button in @[ self.download, self.more ]) {
        [button mas_makeConstraints:^(MASConstraintMaker *make) {
            make.size.mas_equalTo(CGSizeMake(40, 40));
        }];
    }
    [self.shuffle mas_makeConstraints:^(MASConstraintMaker *make) {
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [self.shuffleDot mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.shuffle);
        make.top.equalTo(self.shuffle.mas_bottom).offset(-6);
        make.size.mas_equalTo(CGSizeMake(4, 4));
    }];
}

@end
