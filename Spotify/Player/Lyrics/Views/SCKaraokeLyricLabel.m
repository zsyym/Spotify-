#import "SCKaraokeLyricLabel.h"

@interface SCKaraokeLyricLabel ()

@property (nonatomic, copy) NSString *rawText;
@property (nonatomic, strong) UIFont *cachedFont;
@property (nonatomic, copy) NSArray<NSValue *> *charRanges;
@property (nonatomic, copy) NSArray<NSNumber *> *charStarts;
@property (nonatomic, copy) NSArray<NSNumber *> *charEnds;
@property (nonatomic, assign) CGFloat totalWeight;
@property (nonatomic, strong, nullable) NSMutableAttributedString *workingAttributedText;
@property (nonatomic, strong, nullable) NSAttributedString *inactiveAttributedText;
@property (nonatomic, strong, nullable) NSAttributedString *activeAttributedText;
@property (nonatomic, assign) CGFloat inactiveR;
@property (nonatomic, assign) CGFloat inactiveG;
@property (nonatomic, assign) CGFloat inactiveB;
@property (nonatomic, assign) CGFloat inactiveA;
@property (nonatomic, assign) CGFloat activeR;
@property (nonatomic, assign) CGFloat activeG;
@property (nonatomic, assign) CGFloat activeB;
@property (nonatomic, assign) CGFloat activeA;
@property (nonatomic, assign) NSUInteger lastPaintedEndLocation;
@property (nonatomic, assign, readwrite) CGFloat karaokeProgress;

@end

@implementation SCKaraokeLyricLabel

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) {
        return nil;
    }
    _inactiveColor = [UIColor colorWithWhite:1.0 alpha:0.38];
    _activeColor = UIColor.whiteColor;
    _karaokeProgress = -1.0;
    _charRanges = @[];
    _charStarts = @[];
    _charEnds = @[];
    return self;
}

#pragma mark - Public Methods

+ (NSTimeInterval)effectiveDurationForLines:(NSArray<SCLyricLine *> *)lines
                                    atIndex:(NSInteger)index
                                   duration:(NSTimeInterval)duration {
    if (index == NSNotFound || index < 0 || index >= (NSInteger)lines.count) {
        return 0.35;
    }
    SCLyricLine *line = lines[index];
    NSTimeInterval start = line.startTime;
    NSTimeInterval nextStart =
        (index + 1 < (NSInteger)lines.count) ? lines[index + 1].startTime : (duration > start ? duration : start + 4.0);
    NSTimeInterval rawSpan = MAX(0.35, nextStart - start);

    __block NSUInteger visibleChars = 0;
    NSString *text = line.text ?: @"";
    NSCharacterSet *whitespace = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    [text
        enumerateSubstringsInRange:NSMakeRange(0, text.length)
                           options:NSStringEnumerationByComposedCharacterSequences
                        usingBlock:^(NSString *substring, NSRange substringRange, NSRange enclosingRange, BOOL *stop) {
                            if ([substring stringByTrimmingCharactersInSet:whitespace].length > 0) {
                                visibleChars++;
                            }
                        }];
    NSTimeInterval naturalCap = MAX(3.2, visibleChars * 0.42 + 1.2);
    return MAX(0.35, MIN(rawSpan, naturalCap));
}

+ (CGFloat)progressForStartTime:(NSTimeInterval)startTime
              effectiveDuration:(NSTimeInterval)effectiveDuration
                         atTime:(NSTimeInterval)currentTime {
    if (effectiveDuration <= 0.0) {
        return 0.0;
    }
    CGFloat ratio = (CGFloat)((currentTime - startTime) / effectiveDuration);
    return MAX(0.0, MIN(1.0, ratio));
}

- (void)setLyricText:(nullable NSString *)text
                font:(UIFont *)font
       inactiveColor:(UIColor *)inactiveColor
         activeColor:(UIColor *)activeColor
            progress:(CGFloat)progress {
    NSString *safeText = text ?: @"";
    BOOL textChanged = ![self.rawText isEqualToString:safeText];
    UIFont *resolvedFont = font ?: self.font;
    UIColor *resolvedInactive = inactiveColor ?: [UIColor colorWithWhite:1.0 alpha:0.38];
    UIColor *resolvedActive = activeColor ?: UIColor.whiteColor;
    BOOL styleChanged = (self.cachedFont != resolvedFont && ![self.cachedFont isEqual:resolvedFont]) ||
                        ![self.inactiveColor isEqual:resolvedInactive] || ![self.activeColor isEqual:resolvedActive];

    self.cachedFont = resolvedFont;
    self.inactiveColor = resolvedInactive;
    self.activeColor = resolvedActive;

    if (textChanged) {
        self.rawText = safeText;
        [self rebuildCharacterMetricsForText:safeText];
    }
    if (textChanged || styleChanged) {
        [self rebuildCachedTemplates];
        self.karaokeProgress = -1.0;
    }
    [self updateKaraokeProgress:progress];
}

- (void)updateKaraokeProgress:(CGFloat)progress {
    CGFloat clamped = MAX(0.0, MIN(1.0, progress));
    BOOL hitsBoundary =
        (clamped <= 0.001 && self.karaokeProgress > 0.001) || (clamped >= 0.999 && self.karaokeProgress < 0.999);
    if (self.karaokeProgress >= 0.0 && !hitsBoundary && fabs(clamped - self.karaokeProgress) < 0.012) {
        return;
    }
    self.karaokeProgress = clamped;

    if (self.rawText.length == 0) {
        self.attributedText = nil;
        return;
    }
    if (clamped <= 0.001 || self.totalWeight <= 0.0) {
        self.attributedText = self.inactiveAttributedText;
        self.lastPaintedEndLocation = 0;
        return;
    }
    if (clamped >= 0.999) {
        self.attributedText = self.activeAttributedText;
        self.lastPaintedEndLocation = self.rawText.length;
        return;
    }

    NSMutableAttributedString *attributed = self.workingAttributedText;
    if (!attributed) {
        return;
    }
    NSUInteger fullLength = attributed.length;
    CGFloat feather = 1.15;
    CGFloat sweepHead = clamped * (self.totalWeight + feather);
    CGFloat fullThreshold = sweepHead - feather;

    // Reset previously painted tail region to inactive only where needed.
    if (self.lastPaintedEndLocation > 0 && self.lastPaintedEndLocation <= fullLength) {
        [attributed addAttribute:NSForegroundColorAttributeName
                           value:self.inactiveColor
                           range:NSMakeRange(0, self.lastPaintedEndLocation)];
    }

    NSUInteger solidEndLocation = 0;
    NSUInteger paintedEndLocation = 0;
    NSUInteger count = self.charRanges.count;
    for (NSUInteger i = 0; i < count; i++) {
        NSRange range = self.charRanges[i].rangeValue;
        CGFloat charStart = self.charStarts[i].doubleValue;
        CGFloat charEnd = self.charEnds[i].doubleValue;
        if (charEnd <= fullThreshold) {
            solidEndLocation = NSMaxRange(range);
            paintedEndLocation = solidEndLocation;
        } else if (charStart < sweepHead) {
            CGFloat t = MAX(0.0, MIN(1.0, (sweepHead - charStart) / feather));
            UIColor *blend = [UIColor colorWithRed:(self.inactiveR + (self.activeR - self.inactiveR) * t)
                                             green:(self.inactiveG + (self.activeG - self.inactiveG) * t)
                                              blue:(self.inactiveB + (self.activeB - self.inactiveB) * t)
                                             alpha:(self.inactiveA + (self.activeA - self.inactiveA) * t)];
            [attributed addAttribute:NSForegroundColorAttributeName value:blend range:range];
            paintedEndLocation = NSMaxRange(range);
        } else {
            break;
        }
    }
    if (solidEndLocation > 0) {
        [attributed addAttribute:NSForegroundColorAttributeName
                           value:self.activeColor
                           range:NSMakeRange(0, solidEndLocation)];
    }
    self.lastPaintedEndLocation = paintedEndLocation;
    self.attributedText = attributed;
}

#pragma mark - Private Methods

- (void)rebuildCharacterMetricsForText:(NSString *)text {
    NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
    NSMutableArray<NSNumber *> *starts = [NSMutableArray array];
    NSMutableArray<NSNumber *> *ends = [NSMutableArray array];
    NSCharacterSet *whitespace = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    __block CGFloat cursor = 0.0;

    [text
        enumerateSubstringsInRange:NSMakeRange(0, text.length)
                           options:NSStringEnumerationByComposedCharacterSequences
                        usingBlock:^(NSString *substring, NSRange substringRange, NSRange enclosingRange, BOOL *stop) {
                            BOOL isSpace = [substring stringByTrimmingCharactersInSet:whitespace].length == 0;
                            CGFloat weight = isSpace ? 0.25 : 1.0;
                            [ranges addObject:[NSValue valueWithRange:substringRange]];
                            [starts addObject:@(cursor)];
                            cursor += weight;
                            [ends addObject:@(cursor)];
                        }];

    self.charRanges = ranges;
    self.charStarts = starts;
    self.charEnds = ends;
    self.totalWeight = cursor;
}

- (void)rebuildCachedTemplates {
    [self extractRed:&_inactiveR green:&_inactiveG blue:&_inactiveB alpha:&_inactiveA fromColor:self.inactiveColor];
    [self extractRed:&_activeR green:&_activeG blue:&_activeB alpha:&_activeA fromColor:self.activeColor];

    if (self.rawText.length == 0) {
        self.inactiveAttributedText = nil;
        self.activeAttributedText = nil;
        self.workingAttributedText = nil;
        self.lastPaintedEndLocation = 0;
        return;
    }

    UIFont *font = self.cachedFont ?: self.font;
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.alignment = self.textAlignment;
    paragraph.lineBreakMode = self.lineBreakMode;

    NSDictionary *inactiveAttrs = @{
        NSFontAttributeName : font,
        NSForegroundColorAttributeName : self.inactiveColor,
        NSParagraphStyleAttributeName : paragraph
    };
    NSDictionary *activeAttrs = @{
        NSFontAttributeName : font,
        NSForegroundColorAttributeName : self.activeColor,
        NSParagraphStyleAttributeName : paragraph
    };

    self.inactiveAttributedText = [[NSAttributedString alloc] initWithString:self.rawText attributes:inactiveAttrs];
    self.activeAttributedText = [[NSAttributedString alloc] initWithString:self.rawText attributes:activeAttrs];
    self.workingAttributedText = [[NSMutableAttributedString alloc] initWithString:self.rawText
                                                                        attributes:inactiveAttrs];
    self.lastPaintedEndLocation = 0;
}

- (void)extractRed:(CGFloat *)red
             green:(CGFloat *)green
              blue:(CGFloat *)blue
             alpha:(CGFloat *)alpha
         fromColor:(UIColor *)color {
    if ([color getRed:red green:green blue:blue alpha:alpha]) {
        return;
    }
    CGFloat white = 1.0;
    if ([color getWhite:&white alpha:alpha]) {
        *red = white;
        *green = white;
        *blue = white;
    }
}

@end
