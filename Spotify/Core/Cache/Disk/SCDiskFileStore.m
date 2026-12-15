#import "SCDiskFileStore.h"

@interface SCDiskFileStore ()
@property (nonatomic, copy) NSURL *dataURL;
@property (nonatomic, copy) NSURL *temporaryURL;
@property (nonatomic, copy) NSURL *trashURL;
@property (nonatomic, strong) dispatch_queue_t deletionQueue;
@end

@implementation SCDiskFileStore

#pragma mark - Lifecycle

- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL {
    if ((self = [super init])) {
        _dataURL = [directoryURL URLByAppendingPathComponent:@"data" isDirectory:YES];
        _temporaryURL = [directoryURL URLByAppendingPathComponent:@"tmp" isDirectory:YES];
        _trashURL = [directoryURL URLByAppendingPathComponent:@"trash" isDirectory:YES];
        _deletionQueue =
            dispatch_queue_create("com.spotify.cache.unlink",
                                  dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    }
    return self;
}

#pragma mark - Public Methods

- (BOOL)prepareDirectories {
    for (NSURL *url in @[ self.dataURL, self.temporaryURL, self.trashURL ]) {
        if (![NSFileManager.defaultManager createDirectoryAtURL:url
                                    withIntermediateDirectories:YES
                                                     attributes:nil
                                                          error:nil])
            return NO;
    }
    return YES;
}

- (unsigned long long)availableBytes {
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfFileSystemForPath:self.dataURL.path error:nil];
    return [attributes[NSFileSystemFreeSize] unsignedLongLongValue];
}

- (BOOL)writeData:(NSData *)data filename:(NSString *)filename {
    NSURL *target = [self validatedURL:filename];
    if (!target)
        return NO;
    NSURL *temp = [self.temporaryURL URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    if ([data writeToURL:temp options:0 error:nil] &&
        rename(temp.fileSystemRepresentation, target.fileSystemRepresentation) == 0)
        return YES;
    [NSFileManager.defaultManager removeItemAtURL:temp error:nil];
    return NO;
}

- (NSData *)dataForFilename:(NSString *)filename {
    NSURL *url = [self validatedURL:filename];
    return url ? [NSData dataWithContentsOfURL:url] : nil;
}

- (void)discardFilename:(NSString *)filename {
    NSURL *url = [self validatedURL:filename];
    if (!url)
        return;
    NSURL *trash = [self.trashURL URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    if (rename(url.fileSystemRepresentation, trash.fileSystemRepresentation) == 0)
        [self deleteLater:trash];
}

- (NSSet<NSString *> *)filenames {
    NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:self.dataURL.path error:nil];
    return names ? [NSSet setWithArray:names] : nil;
}

- (void)emptyStagingDirectories {
    for (NSURL *directory in @[ self.temporaryURL, self.trashURL ]) {
        for (NSURL *url in [NSFileManager.defaultManager contentsOfDirectoryAtURL:directory
                                                       includingPropertiesForKeys:nil
                                                                          options:0
                                                                            error:nil])
            [self deleteLater:url];
    }
}

#pragma mark - Private Methods

- (NSURL *)validatedURL:(NSString *)filename {
    if (filename.length != 64 ||
        [filename
            rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet]
                .location != NSNotFound)
        return nil;
    return [self.dataURL URLByAppendingPathComponent:filename];
}

- (void)deleteLater:(NSURL *)url {
    dispatch_async(self.deletionQueue, ^{
        [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    });
}

@end
