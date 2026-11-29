#import "SCArtworkImageView.h"
#import <AFNetworking/AFHTTPSessionManager.h>
#import <AFNetworking/AFImageDownloader.h>
#import "SCTheme.h"

static AFImageDownloader *SCPlaylistArtworkDownloader(void) {
    static AFImageDownloader *downloader;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        downloader = [[AFImageDownloader alloc] init];
        AFHTTPResponseSerializer *serializer = downloader.sessionManager.responseSerializer;
        // The artwork CDN serves some JPEGs with this alias.
        serializer.acceptableContentTypes = [serializer.acceptableContentTypes setByAddingObject:@"image/jpg"];
    });
    return downloader;
}

@interface SCArtworkImageView ()

@property (nonatomic, strong) AFImageDownloadReceipt *receipt;
@property (nonatomic, strong) NSUUID *binding;
@property (nonatomic, copy) NSURL *representedURL;
@property (nonatomic, copy) NSString *representedPlaceholder;

@end

@implementation SCArtworkImageView

#pragma mark - Lifecycle

- (void)dealloc {
    if (_receipt) {
        [SCPlaylistArtworkDownloader() cancelTaskForImageDownloadReceipt:_receipt];
    }
}

#pragma mark - Public Methods

- (void)showURL:(NSURL *)url placeholderName:(NSString *)name {
    [self showURL:url placeholderName:name completion:nil];
}

- (void)showURL:(NSURL *)url placeholderName:(NSString *)name completion:(SCArtworkLoadedBlock)completion {
    if (url && self.binding && [url isEqual:self.representedURL]) {
        if (!self.receipt && self.image && completion) {
            completion(self.image);
        }
        return;
    }
    if (!url && !self.representedURL && name.length && [name isEqualToString:self.representedPlaceholder] &&
        self.image) {
        if (completion) {
            completion(self.image);
        }
        return;
    }

    self.representedURL = url;
    self.representedPlaceholder = name;
    [self cancelArtworkLoad];

    UIImage *placeholder = name.length ? [UIImage imageNamed:name] : nil;
    if (!placeholder) {
        placeholder = [SCImagePlaceholder artworkPlaceholder];
    }
    self.image = placeholder;
    if (!url) {
        if (completion && placeholder) {
            completion(placeholder);
        }
        return;
    }

    NSUUID *binding = [NSUUID UUID];
    self.binding = binding;
    __weak typeof(self) weakSelf = self;
    self.receipt = [SCPlaylistArtworkDownloader() downloadImageForURLRequest:[NSURLRequest requestWithURL:url]
        withReceiptID:binding
        success:^(NSURLRequest *request, NSHTTPURLResponse *response, UIImage *image) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || self.binding != binding) {
                return;
            }
            BOOL fromNetwork = response != nil;
            self.receipt = nil;
            if (fromNetwork) {
                [SCAnimation crossDissolveView:self
                                      duration:0.22
                                       updates:^{
                                           self.image = image;
                                       }];
            } else {
                self.image = image;
            }
            if (completion) {
                completion(image);
            }
        }
        failure:^(NSURLRequest *request, NSHTTPURLResponse *response, NSError *error) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || self.binding != binding) {
                return;
            }
            self.receipt = nil;
            if (completion && self.image) {
                completion(self.image);
            }
        }];
}

- (void)cancelArtworkLoad {
    self.binding = nil;
    if (self.receipt) {
        [SCPlaylistArtworkDownloader() cancelTaskForImageDownloadReceipt:self.receipt];
    }
    self.receipt = nil;
}

@end
