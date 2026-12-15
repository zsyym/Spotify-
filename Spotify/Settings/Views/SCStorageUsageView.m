#import "SCStorageUsageView.h"
#import "SCMusicStyle.h"
#import "SCArtworkCache.h"
#import "SCLyricsProvider.h"
#import "SCAudioCache.h"

@interface SCStorageUsageView ()

@property (nonatomic, assign) NSUInteger measurement;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) UIView *bar;
@property (nonatomic, copy) NSArray<UILabel *> *legend;
@property (nonatomic, copy) NSArray<UIView *> *segments;
@property (nonatomic, copy) NSArray<NSString *> *names;

@end

@implementation SCStorageUsageView

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setupUI];
        [self setupConstraints];
    }
    return self;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) {
        [self measure];
    }
}

#pragma mark - Public Methods

- (void)measure {
    NSUInteger generation = ++self.measurement;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        NSDictionary *disk = [fm attributesOfFileSystemForPath:NSHomeDirectory() error:NULL];
        NSURL *bundle = NSBundle.mainBundle.bundleURL;
        unsigned long long appBytes = 0;
        __block BOOL complete = YES;
        NSDirectoryEnumerator *files = [fm enumeratorAtURL:bundle
                                includingPropertiesForKeys:@[ NSURLIsRegularFileKey, NSURLFileSizeKey ]
                                                   options:0
                                              errorHandler:^BOOL(NSURL *url, NSError *error) {
                                                  complete = NO;
                                                  return YES;
                                              }];
        for (NSURL *url in files) {
            NSDictionary *attrs = [url resourceValuesForKeys:@[ NSURLIsRegularFileKey, NSURLFileSizeKey ] error:NULL];
            if (!attrs) {
                complete = NO;
                continue;
            }
            if ([attrs[NSURLIsRegularFileKey] boolValue]) {
                appBytes += [attrs[NSURLFileSizeKey] unsignedLongLongValue];
            }
        }
        NSNumber *total = disk[NSFileSystemSize];
        NSNumber *free = disk[NSFileSystemFreeSize];
        double used = MAX(0, total.doubleValue - free.doubleValue);
        [SCArtworkCache measureDisk:^(NSUInteger count, NSUInteger bytes) {
            if (weakSelf.measurement != generation)
                return;
            [SCLyricsProvider.sharedProvider measureDiskWithCompletion:^(NSUInteger lyricCount, NSUInteger lyricBytes) {
                if (weakSelf.measurement != generation)
                    return;
                [SCAudioCache.sharedStore measure:^(NSUInteger segmentCount, NSUInteger audioBytes) {
                    if (weakSelf.measurement != generation)
                        return;
                    NSArray *sizes = @[
                        complete && files ? @(appBytes) : NSNull.null,
                        @(bytes),
                        @(lyricBytes),
                        @(audioBytes),
                        total && free && complete && files
                            ? @(MAX(0, used - appBytes - bytes - lyricBytes - audioBytes))
                            : NSNull.null,
                        free ?: NSNull.null
                    ];
                    [weakSelf showSizes:sizes total:total count:count lyricCount:lyricCount segmentCount:segmentCount];
                }];
            }];
        }];
    });
}

#pragma mark - UI Setup

- (void)setupUI {
    self.stack = [UIStackView new];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.spacing = SCSpacingSM;
    [self addSubview:self.stack];

    UILabel *title = [SCTypography labelWithFont:SCTypography.sectionTitle color:SCColor.textPrimary lines:1];
    title.text = @"Device storage";
    [self.stack addArrangedSubview:title];

    self.bar = [UIView new];
    self.bar.clipsToBounds = YES;
    self.bar.layer.cornerRadius = 5;
    self.bar.backgroundColor = SCColor.surfaceElevated;
    [self.stack addArrangedSubview:self.bar];

    NSMutableArray *labels = [NSMutableArray new];
    NSMutableArray *layers = [NSMutableArray new];
    self.names = @[
        @"App storage (installed bundle)",
        @"Artwork cache",
        @"Lyrics cache",
        @"Audio cache",
        @"Other used space",
        @"Available storage"
    ];
    NSArray<UIColor *> *colors = @[
        SCColor.primaryGreen,
        SCColor.warmAccent,
        [SCColor colorWithHex:0x60BFF4],
        [SCColor colorWithHex:0xB598DD],
        [SCColor colorWithHex:0x82758F],
        [SCColor colorWithHex:0xA4B4BB]
    ];
    for (NSUInteger i = 0; i < self.names.count; i++) {
        UIView *segment = [UIView new];
        segment.backgroundColor = colors[i];
        [self.bar addSubview:segment];
        [layers addObject:segment];
        UILabel *label = [SCTypography labelWithFont:SCTypography.caption color:colors[i] lines:1];
        label.text = self.names[i];
        [labels addObject:label];
        [self.stack addArrangedSubview:label];
    }
    self.legend = labels;
    self.segments = layers;
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.stack mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self).insets(UIEdgeInsetsMake(SCSpacingMD, SCSpacingMD, SCSpacingMD, SCSpacingMD));
    }];
    [self.bar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.height.mas_equalTo(10);
    }];
    [self updateSegmentWidths:nil];
}

- (void)updateSegmentWidths:(NSArray<NSNumber *> *)fractions {
    UIView *previous = nil;
    for (NSUInteger i = 0; i < self.segments.count; i++) {
        UIView *segment = self.segments[i];
        [segment mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.top.bottom.equalTo(self.bar);
            make.left.equalTo(previous ? previous.mas_right : self.bar.mas_left);
            CGFloat fraction = fractions[i].doubleValue;
            if (fraction > 0) {
                make.width.equalTo(self.bar.mas_width).multipliedBy(fraction);
            } else {
                make.width.mas_equalTo(0);
            }
        }];
        previous = segment;
    }
}

#pragma mark - Private Methods

- (void)showSizes:(NSArray *)sizes
            total:(NSNumber *)total
            count:(NSUInteger)count
       lyricCount:(NSUInteger)lyricCount
     segmentCount:(NSUInteger)segmentCount {
    NSMutableArray *fractions = [NSMutableArray new];
    BOOL valid = total.doubleValue > 0 && ![sizes containsObject:NSNull.null];
    for (NSUInteger i = 0; i < sizes.count; i++) {
        NSNumber *value = sizes[i];
        NSString *size = value == (id)NSNull.null
                             ? @"Unavailable"
                             : [NSByteCountFormatter stringFromByteCount:value.longLongValue
                                                              countStyle:NSByteCountFormatterCountStyleFile];
        if (i == 1) {
            size =
                [NSString stringWithFormat:@"%@ · %lu %@", size, (unsigned long)count, count == 1 ? @"file" : @"files"];
        } else if (i == 2) {
            size = [NSString stringWithFormat:@"%@ · %lu %@",
                                              size,
                                              (unsigned long)lyricCount,
                                              lyricCount == 1 ? @"entry" : @"entries"];
        } else if (i == 3) {
            size = [NSString stringWithFormat:@"%@ · %lu %@",
                                              size,
                                              (unsigned long)segmentCount,
                                              segmentCount == 1 ? @"segment" : @"segments"];
        }
        self.legend[i].text = [NSString stringWithFormat:@"●  %@ · %@", self.names[i], size];
        [fractions addObject:@(valid ? MIN(1, value.doubleValue / total.doubleValue) : 0)];
    }
    [self updateSegmentWidths:fractions];
}

@end
