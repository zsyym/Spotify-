#import "SCArtworkCache.h"
#import "SCArtworkImageView.h"
#import <SDWebImage/SDWebImage.h>

static void SCWait(BOOL (^ready)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:8];
    while (!ready() && limit.timeIntervalSinceNow > 0) {
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    NSCAssert(ready(), @"Timed out");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSCAssert(argc == 3, @"Expected fixture directory and cold/warm phase");
        NSString *folder = @(argv[1]);
        SDImageCache.defaultDiskCacheDirectory = folder;
        NSURL *url = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"cover.png"]];
        BOOL cold = [@(argv[2]) isEqual:@"cold"];
        if (cold) {
            UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1024, 1024)];
            NSData *png = [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
                [UIColor.redColor setFill];
                UIRectFill((CGRect){CGPointZero, CGSizeMake(1024, 1024)});
            }];
            NSCAssert([png writeToURL:url atomically:YES], @"Fixture");
        } else {
            NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:url.path], @"Disk-only phase");
        }
        SCArtworkImageView *view = [SCArtworkImageView new];
        __block UIImage *loaded;
        __block BOOL obsolete = NO;
        NSURL *missing = [url URLByAppendingPathExtension:@"missing"];
        if (cold) {
            NSURL *previous = [url URLByAppendingPathExtension:@"previous.png"];
            NSCAssert([NSFileManager.defaultManager copyItemAtURL:url toURL:previous error:NULL], @"Previous cover");
            for (NSUInteger i = 0; i < 20; i++) {
                [view showURL:previous
                    placeholderName:nil
                         completion:^(UIImage *image) {
                             obsolete = YES;
                         }];
                [view cancelArtworkLoad];
            }
        }
        [view showURL:url
            placeholderName:nil
                 completion:^(UIImage *image) {
                     loaded = image;
                 }];
        SCWait(^BOOL {
            return loaded != nil;
        });
        NSCAssert(!obsolete && view.image == loaded, @"Only current binding may render");
        CGFloat pixels = 64 * MAX(1, view.traitCollection.displayScale);
        NSCAssert(CGImageGetWidth(loaded.CGImage) <= ceil(pixels), @"Downsample");
        SDImageCache *cache = (SDImageCache *)SCArtworkCache.manager.imageCache;
        NSString *key = [SCArtworkCache.manager
            cacheKeyForURL:url
                   context:@{
                       SDWebImageContextImageThumbnailPixelSize : [NSValue valueWithCGSize:CGSizeMake(pixels, pixels)]
                   }];
        NSCAssert([cache imageFromMemoryCacheForKey:key], @"Variant should be resident");
        SCArtworkImageView *second = [SCArtworkImageView new];
        __block BOOL memory = NO;
        [second showURL:url
            placeholderName:nil
                 completion:^(UIImage *image) {
                     memory = image == loaded;
                 }];
        SCWait(^BOOL {
            return memory;
        });
        [second showURL:missing placeholderName:nil];
        UIImage *placeholder = second.image;
        SCWait(^BOOL {
            return !SCArtworkCache.manager.isRunning;
        });
        NSCAssert(placeholder && second.image == placeholder, @"Failure preserves placeholder");
        __block BOOL measured = NO;
        [SCArtworkCache measureDisk:^(NSUInteger count, NSUInteger bytes) {
            measured = count > 0 && bytes > 0;
        }];
        SCWait(^BOOL {
            return measured;
        });
        if (cold) {
            NSCAssert([NSFileManager.defaultManager removeItemAtURL:url error:NULL], @"Remove original before restart");
        } else {
            NSString *other = [folder stringByAppendingPathComponent:@"other-business.data"];
            NSCAssert([@"keep" writeToFile:other atomically:YES encoding:NSUTF8StringEncoding error:NULL], @"Sentinel");
            __block BOOL empty = NO;
            [SCArtworkCache clearWithCompletion:^{
                [SCArtworkCache measureDisk:^(NSUInteger count, NSUInteger bytes) {
                    empty = count == 0 && bytes == 0;
                }];
            }];
            SCWait(^BOOL {
                return empty;
            });
            NSCAssert(![cache imageFromMemoryCacheForKey:key] && [NSFileManager.defaultManager fileExistsAtPath:other],
                      @"Cache isolation");
        }
        NSLog(@"Artwork %@ checks passed", @(argv[2]));
    }
    return 0;
}
