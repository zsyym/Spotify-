#import "SCKaraokeLyricLabel.h"
#import "SCLyricsTimeline.h"

@interface SCKaraokeLyricLabel ()
@property (nonatomic, strong) NSTextStorage *storage;
@property (nonatomic, strong) NSTextStorage *activeStorage;
@property (nonatomic, strong) NSLayoutManager *activeLayout;
@property (nonatomic, strong) NSLayoutManager *textLayout;
@property (nonatomic, strong) NSTextContainer *textContainer;
@property (nonatomic, strong) SCLyricLine *timedLine;
@property (nonatomic, copy) NSArray<NSArray<NSValue *> *> *wordRects;
@property (nonatomic, assign) CGSize cachedSize;
@property (nonatomic, strong) UIFont *layoutFont;
@property (nonatomic, assign) NSInteger cachedLineCount;
@property (nonatomic, assign) NSTextAlignment cachedAlignment;
@property (nonatomic, assign) CGPoint drawingOrigin;
@property (nonatomic, assign) BOOL layoutDirty, supportsWordSweep;
@property (nonatomic, assign) int64_t timeMs;
@property (nonatomic, assign, readwrite) CGFloat karaokeProgress;
@end

@implementation SCKaraokeLyricLabel

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setupUI];
        _timeMs = -1;
        _layoutDirty = YES;
    }
    return self;
}

#pragma mark - Public Methods

- (void)setLyricText:(NSString *)text
                font:(UIFont *)font
       inactiveColor:(UIColor *)inactiveColor
         activeColor:(UIColor *)activeColor
            progress:(CGFloat)progress {
    NSString *resolved = text ?: @"";
    if (![self.text isEqual:resolved] || ![self.font isEqual:font] || ![self.inactiveColor isEqual:inactiveColor] ||
        ![self.activeColor isEqual:activeColor]) {
        self.text = resolved;
        self.font = font;
        self.inactiveColor = inactiveColor;
        self.layoutDirty = YES;
    }
    self.activeColor = activeColor;
    [self updateKaraokeProgress:progress];
}

- (void)setTimedLine:(SCLyricLine *)line {
    if (_timedLine == line)
        return;
    _timedLine = line;
    self.layoutDirty = YES;
    // TextKit 支持双向排版；渐进扫色只用于已验证的非 RTL 文本，其他文字整行高亮。
    self.supportsWordSweep =
        [line.text rangeOfCharacterFromSet:[NSCharacterSet characterSetWithRange:NSMakeRange(0x0590, 0x0900 - 0x0590)]]
            .location == NSNotFound;
    [self setNeedsDisplay];
}

- (void)updateTimeMs:(int64_t)time {
    self.timeMs = time;
    [self setNeedsDisplay];
}

- (void)updateKaraokeProgress:(CGFloat)progress {
    self.karaokeProgress = MAX(0, MIN(1, progress));
    [self setNeedsDisplay];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.inactiveColor = [UIColor colorWithWhite:1 alpha:0.38];
    self.activeColor = UIColor.whiteColor;
}

#pragma mark - Private Methods

- (void)prepareTextLayout {
    if (!self.layoutDirty && CGSizeEqualToSize(self.cachedSize, self.bounds.size) &&
        [self.layoutFont isEqual:self.font] && self.cachedLineCount == self.numberOfLines &&
        self.cachedAlignment == self.textAlignment)
        return;
    self.layoutDirty = NO;
    self.cachedSize = self.bounds.size;
    self.layoutFont = self.font;
    self.cachedLineCount = self.numberOfLines;
    self.cachedAlignment = self.textAlignment;
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.alignment = self.textAlignment;
    style.lineBreakMode = self.numberOfLines == 1 ? self.lineBreakMode : NSLineBreakByWordWrapping;
    self.storage = [[NSTextStorage alloc] initWithString:self.text ?: @""
                                              attributes:@{
                                                  NSFontAttributeName : self.font,
                                                  NSForegroundColorAttributeName : self.inactiveColor,
                                                  NSParagraphStyleAttributeName : style
                                              }];
    self.textLayout = [NSLayoutManager new];
    self.textContainer = [[NSTextContainer alloc] initWithSize:self.bounds.size];
    self.textContainer.lineFragmentPadding = 0;
    self.textContainer.maximumNumberOfLines = self.numberOfLines;
    self.textContainer.lineBreakMode = style.lineBreakMode;
    [self.storage addLayoutManager:self.textLayout];
    [self.textLayout addTextContainer:self.textContainer];
    [self.textLayout ensureLayoutForTextContainer:self.textContainer];
    CGRect used = [self.textLayout usedRectForTextContainer:self.textContainer];
    self.drawingOrigin = CGPointMake(0, MAX(0, (self.bounds.size.height - used.size.height) / 2));
    NSMutableArray *ranges = [NSMutableArray new];
    for (SCLyricWord *word in self.timedLine.words) {
        NSMutableArray *rects = [NSMutableArray new];
        if (word.textRange.location <= self.storage.length &&
            word.textRange.length <= self.storage.length - word.textRange.location) {
            NSRange glyphs = [self.textLayout glyphRangeForCharacterRange:word.textRange actualCharacterRange:NULL];
            [self.textLayout enumerateEnclosingRectsForGlyphRange:glyphs
                                         withinSelectedGlyphRange:NSMakeRange(NSNotFound, 0)
                                                  inTextContainer:self.textContainer
                                                       usingBlock:^(CGRect rect, BOOL *stop) {
                                                           [rects addObject:[NSValue valueWithCGRect:rect]];
                                                       }];
        }
        [ranges addObject:rects.copy];
    }
    self.wordRects = ranges.copy;
    self.activeStorage = [[NSTextStorage alloc] initWithAttributedString:self.storage];
    [self.activeStorage addAttribute:NSForegroundColorAttributeName
                               value:self.activeColor
                               range:NSMakeRange(0, self.storage.length)];
    self.activeLayout = [NSLayoutManager new];
    NSTextContainer *activeContainer = [[NSTextContainer alloc] initWithSize:self.bounds.size];
    activeContainer.lineFragmentPadding = 0;
    activeContainer.maximumNumberOfLines = self.numberOfLines;
    activeContainer.lineBreakMode = style.lineBreakMode;
    [self.activeStorage addLayoutManager:self.activeLayout];
    [self.activeLayout addTextContainer:activeContainer];
    [self.activeLayout ensureLayoutForTextContainer:activeContainer];
}

- (void)drawTextInRect:(CGRect)rect {
    [self prepareTextLayout];
    NSRange glyphs = [self.textLayout glyphRangeForTextContainer:self.textContainer];
    [self.textLayout drawGlyphsForGlyphRange:glyphs atPoint:self.drawingOrigin];
    if (self.karaokeProgress <= 0 || !self.storage.length)
        return;
    UIBezierPath *clip = [UIBezierPath bezierPath];
    BOOL timed = self.timedLine.words.count && self.supportsWordSweep && !UIAccessibilityIsReduceMotionEnabled();
    if (timed) {
        NSInteger current = [SCLyricsTimeline wordIndexInLine:self.timedLine timeMs:self.timeMs];
        if (current == NSNotFound)
            return;
        for (NSInteger i = 0; i <= current; i++) {
            double progress = [SCLyricsTimeline wordProgress:self.timedLine.words[i] timeMs:self.timeMs];
            CGFloat width = 0;
            for (NSValue *value in self.wordRects[i])
                width += value.CGRectValue.size.width;
            CGFloat remaining = width * progress;
            for (NSValue *value in self.wordRects[i]) {
                CGRect highlight = value.CGRectValue;
                CGFloat consumed = MIN(highlight.size.width, remaining);
                highlight.size.width = MAX(0, consumed);
                highlight.origin.x += self.drawingOrigin.x;
                highlight.origin.y += self.drawingOrigin.y;
                [clip appendPath:[UIBezierPath bezierPathWithRect:highlight]];
                remaining -= consumed;
            }
        }
    } else {
        [clip appendPath:[UIBezierPath bezierPathWithRect:self.bounds]];
    }
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSaveGState(context);
    [clip addClip];
    // 两种颜色的字形布局仅在文本/几何变化时创建；帧回调只更新裁剪路径。
    [self.activeLayout drawGlyphsForGlyphRange:glyphs atPoint:self.drawingOrigin];
    CGContextRestoreGState(context);
}

@end
