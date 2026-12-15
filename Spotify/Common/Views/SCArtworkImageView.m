#import "SCArtworkImageView.h"
#import "SCArtworkCache.h"
#import "SCTheme.h"
#import <SDWebImage/UIImageView+WebCache.h>

@interface SCArtworkImageView ()
@property (nonatomic, assign) NSUInteger generation;
@property (nonatomic, copy) NSURL *representedURL;
@property (nonatomic, copy) NSString *representedPlaceholder;
@property (nonatomic, assign) CGFloat representedPixels;
@property (nonatomic, assign) BOOL loaded;
@property (nonatomic, copy) SCArtworkLoadedBlock pendingCompletion;
@end

@implementation SCArtworkImageView

#pragma mark - Lifecycle

- (void)dealloc {
    [self sd_cancelCurrentImageLoad];
}

#pragma mark - Public Methods

- (void)showURL:(NSURL *)url placeholderName:(NSString *)name {
    [self showURL:url placeholderName:name completion:nil];
}

- (void)showURL:(NSURL *)url placeholderName:(NSString *)name completion:(SCArtworkLoadedBlock)completion {
    CGFloat points = self.thumbnailSide > 0 ? self.thumbnailSide : 64;
    CGFloat pixels = ceil(points * MAX(1, self.traitCollection.displayScale));
    if (url && [url isEqual:self.representedURL] && self.representedPixels == pixels &&
        (name == self.representedPlaceholder || [name isEqual:self.representedPlaceholder])) {
        if (self.loaded && completion) {
            completion(self.image);
        } else if (completion) {
            self.pendingCompletion = completion;
        }
        return;
    }
    [self cancelArtworkLoad];
    self.representedURL = url;
    self.representedPlaceholder = name;
    self.representedPixels = pixels;
    UIImage *placeholder = (name.length && ![name hasPrefix:@"SCCover"] ? [UIImage imageNamed:name] : nil)
                               ?: [SCImagePlaceholder artworkPlaceholder];
    self.image = placeholder;
    if (!url) {
        if (completion)
            completion(placeholder);
        return;
    }

    NSUInteger generation = self.generation;
    self.pendingCompletion = completion;
    NSDictionary *context = @{
        SDWebImageContextCustomManager : SCArtworkCache.manager,
        SDWebImageContextImageThumbnailPixelSize : [NSValue valueWithCGSize:CGSizeMake(pixels, pixels)]
    };
#if DEBUG
    [SCArtworkCache recordRequest];
    CFTimeInterval start = CACurrentMediaTime();
#endif
    __weak typeof(self) weakSelf = self;
    [self sd_setImageWithURL:url
            placeholderImage:placeholder
                     options:SDWebImageAvoidAutoSetImage | SDWebImageRetryFailed
                     context:context
                    progress:nil
                   completed:^(UIImage *image, NSError *error, SDImageCacheType type, NSURL *imageURL) {
#if DEBUG
                       [SCArtworkCache recordResult:type error:error elapsed:CACurrentMediaTime() - start];
#endif
                       __strong typeof(weakSelf) self = weakSelf;
                       if (!self || self.generation != generation)
                           return;
                       SCArtworkLoadedBlock callback = self.pendingCompletion;
                       self.pendingCompletion = nil;
                       if (!image || error) {
                           self.representedURL = nil;
                           return;
                       }
                       self.loaded = YES;
                       if (type == SDImageCacheTypeNone) {
                           [SCAnimation crossDissolveView:self
                                                 duration:0.22
                                                  updates:^{
                                                      self.image = image;
                                                  }];
                       } else {
                           self.image = image;
                       }
                       if (callback)
                           callback(image);
                   }];
}

- (void)cancelArtworkLoad {
    self.generation++;
    self.loaded = NO;
    self.pendingCompletion = nil;
    self.representedURL = nil;
    [self sd_cancelCurrentImageLoad];
}
@end
