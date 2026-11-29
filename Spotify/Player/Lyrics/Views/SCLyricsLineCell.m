#import "SCLyricsLineCell.h"
#import "SCMusicStyle.h"

@interface SCLyricsLineCell ()

@property (nonatomic, strong) UILabel *lyricLabel;
@property (nonatomic, strong) UILabel *translationLabel;
@property (nonatomic, strong) UIStackView *stack;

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
                 animated:(BOOL)animated {
    self.lyricLabel.text = line.text;
    NSString *translation = showTranslation ? line.translatedText : nil;
    self.translationLabel.text = translation;
    self.translationLabel.hidden = translation.length == 0;

    BOOL isCurrent = (state == SCLyricLineStateCurrent);
    UIFont *lyricFont = isCurrent ? SCTypography.lyricActive : SCTypography.lyricInactive;
    UIFont *transFont = isCurrent ? [SCTypography scaledFontOfSize:16 weight:UIFontWeightMedium]
                                  : [SCTypography scaledFontOfSize:15 weight:UIFontWeightRegular];
    CGFloat alpha = 1.0;
    switch (state) {
        case SCLyricLineStateCurrent:
            alpha = 1.0;
            break;
        case SCLyricLineStatePast:
            alpha = 0.28;
            break;
        case SCLyricLineStateUpcoming:
            alpha = 0.48;
            break;
        case SCLyricLineStatePlain:
            alpha = 0.88;
            break;
    }

    dispatch_block_t updates = ^{
        self.lyricLabel.font = lyricFont;
        self.translationLabel.font = transFont;
        self.lyricLabel.textColor = [UIColor colorWithWhite:1.0 alpha:alpha];
        self.translationLabel.textColor = [UIColor colorWithWhite:1.0 alpha:(isCurrent ? 0.84 : alpha * 0.82)];
        self.lyricLabel.layer.shadowOpacity = isCurrent ? 0.24 : 0.0;
    };

    if (animated && self.window && ![SCAnimation reduceMotionEnabled]) {
        [UIView
            animateWithDuration:0.24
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

#pragma mark - UI Setup

- (void)setupUI {
    self.backgroundColor = UIColor.clearColor;
    self.selectionStyle = UITableViewCellSelectionStyleNone;

    self.lyricLabel = [SCTypography labelWithFont:SCTypography.lyricInactive color:SCColor.textPrimary lines:0];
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
