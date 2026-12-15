#import "SCHomePlaylistCell.h"
#import "SCMusicStyle.h"
#import "SCPlaylistCardView.h"

@interface SCHomePlaylistCell ()

@property (nonatomic, strong) SCPlaylistCardView *cardView;

@end

@implementation SCHomePlaylistCell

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
    [self.cardView cancelArtworkLoad];
}

#pragma mark - Public Methods

- (void)configureWithItem:(id<SCMusicItem>)item album:(BOOL)album {
    [self configureWithItem:item album:album featured:NO];
}

- (void)configureWithItem:(id<SCMusicItem>)item album:(BOOL)album featured:(BOOL)featured {
    [self.cardView configureWithItem:item showsSubtitle:!album featured:featured];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [SCAnimation animatePressOnView:self.contentView pressed:highlighted];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.cardView = [SCPlaylistCardView new];
    self.cardView.userInteractionEnabled = NO;
    [self.contentView addSubview:self.cardView];
}

#pragma mark - Constraints

- (void)setupConstraints {
    [self.cardView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.contentView);
    }];
}

@end
