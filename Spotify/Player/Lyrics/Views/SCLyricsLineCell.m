#import "SCLyricsLineCell.h"
#import "SCKaraokeLyricLabel.h"
#import "SCMusicStyle.h"

@interface SCLyricsLineCell ()

@property (nonatomic, strong) SCKaraokeLyricLabel *lyricLabel;
@property (nonatomic, strong) UILabel *translationLabel;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, assign) SCLyricLineState currentState;

@end

@implementation SCLyricsLineCell

#pragma mark - Lifecycle

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

#pragma mark - Public Methods

- (void)configureWithLine:(SCLyricLine *)line
          showTranslation:(BOOL)showTranslation
                    state:(SCLyricLineState)state
                 progress:(CGFloat)progress
                 animated:(BOOL)animated {
    self.currentState = state;
    [self.lyricLabel setTimedLine:line];
    NSString *translation = showTranslation ? line.translatedText : nil;
    self.translationLabel.text = translation;
    self.translationLabel.hidden = translation.length == 0;

    BOOL isCurrent = (state == SCLyricLineStateCurrent);
    UIFont *lyricFont = SCTypography.lyricActive;
    UIFont *transFont = [SCTypography scaledFontOfSize:16 weight:UIFontWeightMedium];
    CGFloat inactiveAlpha = 0.36;
    CGFloat effectiveProgress = 0.0;
    switch (state) {
        case SCLyricLineStateCurrent:
            inactiveAlpha = 0.36;
            effectiveProgress = 1;
            break;
        case SCLyricLineStatePast:
            inactiveAlpha = 0.30;
            effectiveProgress = 0.0;
            break;
        case SCLyricLineStateUpcoming:
            inactiveAlpha = 0.36;
            effectiveProgress = 0.0;
            break;
        case SCLyricLineStatePlain:
            inactiveAlpha = 0.86;
            effectiveProgress = 0.0;
            break;
    }

    UIColor *inactiveColor = [UIColor colorWithWhite:1.0 alpha:inactiveAlpha];
    dispatch_block_t updates = ^{
        [self.lyricLabel setLyricText:line.text
                                 font:lyricFont
                        inactiveColor:inactiveColor
                          activeColor:UIColor.whiteColor
                             progress:effectiveProgress];
        self.translationLabel.font = transFont;
        self.translationLabel.textColor = [UIColor colorWithWhite:1.0 alpha:(isCurrent ? 0.84 : inactiveAlpha * 0.88)];
        self.lyricLabel.layer.shadowOpacity = isCurrent ? 0.24 : 0.0;
    };

    if (animated && self.window && ![SCAnimation reduceMotionEnabled]) {
        [UIView
            animateWithDuration:0.22
                          delay:0
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:updates
                     completion:nil];
    } else {
        updates();
    }

    self.accessibilityTraits =
        (state == SCLyricLineStatePlain) ? UIAccessibilityTraitStaticText : UIAccessibilityTraitButton;
    if (isCurrent) {
        self.accessibilityTraits |= UIAccessibilityTraitSelected;
    }
}

- (void)updateTimeMs:(int64_t)time {
    if (self.currentState == SCLyricLineStateCurrent)
        [self.lyricLabel updateTimeMs:time];
}

- (void)updateKaraokeProgress:(CGFloat)progress {
    if (self.currentState == SCLyricLineStateCurrent) {
        [self.lyricLabel updateKaraokeProgress:progress];
    }
}

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = UIColor.clearColor;
    self.selectionStyle = UITableViewCellSelectionStyleNone;

    self.lyricLabel = [SCKaraokeLyricLabel new];
    self.lyricLabel.font = SCTypography.lyricInactive;
    self.lyricLabel.numberOfLines = 0;
    self.lyricLabel.adjustsFontForContentSizeCategory = YES;
    self.lyricLabel.layer.shadowColor = UIColor.whiteColor.CGColor;
    self.lyricLabel.layer.shadowRadius = 8;
    self.lyricLabel.layer.shadowOffset = CGSizeZero;
    self.lyricLabel.layer.shadowOpacity = 0.0;

    self.translationLabel = [SCTypography labelWithFont:[SCTypography scaledFontOfSize:15 weight:UIFontWeightRegular]
                                                  color:SCColor.textSecondary
                                                  lines:0];

    self.stack = [[UIStackView alloc] initWithArrangedSubviews:@[ self.lyricLabel, self.translationLabel ]];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.spacing = 6;
    [self.contentView addSubview:self.stack];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.stack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.contentView).offset(14);
        make.bottom.equalTo(self.contentView).offset(-14);
        make.leading.equalTo(self.contentView).offset(SCSpacingXL);
        make.trailing.equalTo(self.contentView).offset(-SCSpacingXL);
    }];
}

@end
