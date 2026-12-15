#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
cache=Spotify/Core/Cache/Memory
disk=( -I"$cache/../Disk" -I"$cache/../Hybrid" "$cache"/../{Disk,Hybrid}/*.m -lsqlite3 )
output=$(mktemp -d)
bundle="$output/SCMemoryCacheTests.xctest"
trap 'rm -rf "$output"' EXIT
mkdir -p "$bundle/Contents/MacOS"
frameworks="$(xcrun --sdk macosx --show-sdk-platform-path)/Developer/Library/Frameworks"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>SCMemoryCacheTests</string><key>CFBundleIdentifier</key><string>local.spotify.cache.tests</string><key>CFBundlePackageType</key><string>BNDL</string></dict></plist>
PLIST

echo "==> Running memory, disk and hybrid cache XCTest suite..."
xcrun --sdk macosx clang -bundle -fobjc-arc -Wall -Wextra -Werror \
  -isysroot "$(xcrun --sdk macosx --show-sdk-path)" \
  -F"$frameworks" -Wl,-rpath,"$frameworks" \
  -framework Foundation -framework XCTest \
  -I"$cache" \
  "$cache/SCLinkedNode.m" \
  "$cache/SCLinkedList.m" \
  "$cache/SCMemoryCacheConfiguration.m" \
  "$cache/SCCacheStatistics.m" \
  "$cache/SCMemoryCache.m" \
  "${disk[@]}" Tests/Cache/{SCMemoryCacheTests,SCDiskCacheTests}.m \
  -o "$bundle/Contents/MacOS/SCMemoryCacheTests"
xcrun xctest "$bundle"

if [[ "${1:-}" == "--tsan" ]]; then
    echo "==> Running Thread Sanitizer (-fsanitize=thread) concurrency check..."
    tsan_bin="$output/tsan_runner"
    cat > "$output/tsan_runner.m" <<'OBJC'
#import <Foundation/Foundation.h>
#import "SCMemoryCache.h"
#import "SCDiskCache.h"

int main(void) {
    @autoreleasepool {
        SCMemoryCacheConfiguration *config = [SCMemoryCacheConfiguration defaultConfiguration];
        config.countLimit = 16;
        config.costLimit = 512;
        config.defaultTTL = 0.005;
        config.autoTrimInterval = 0.005;
        config.shouldReleaseObjectsAsynchronously = YES;
        SCMemoryCache<NSString *, NSString *> *cache = [[SCMemoryCache alloc] initWithConfiguration:config];

        NSURL *root = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
        SCDiskCacheConfiguration *diskConfig = [SCDiskCacheConfiguration configurationWithDirectoryURL:root];
        diskConfig.inlineThreshold = 8;
        diskConfig.autoTrimInterval = 0.05;
        diskConfig.countLimit = 16;
        SCDiskCache *disk = [[SCDiskCache alloc] initWithConfiguration:diskConfig];
        dispatch_queue_t q = dispatch_queue_create("com.spotify.cache.tsan", DISPATCH_QUEUE_CONCURRENT);
        dispatch_group_t g = dispatch_group_create();
        for (NSUInteger w = 0; w < 8; w++) {
            dispatch_group_async(g, q, ^{
                for (NSUInteger i = 0; i < 600; i++) {
                    NSString *key = [NSString stringWithFormat:@"k_%lu", (unsigned long)((i * 7 + w * 3) % 30)];
                    if (i % 4 == 0) [disk setData:[NSMutableData dataWithLength:i % 20] forKey:key extendedData:nil];
                    else if (i % 4 == 1) [disk removeDataForKey:key];
                    else (void)[disk dataForKey:key];
                    switch ((i + w) % 8) {
                        case 0:
                        case 1:
                            [cache setObject:[NSString stringWithFormat:@"v_%lu", (unsigned long)i]
                                      forKey:key
                                        cost:(i % 64) + 1
                                         ttl:(i % 2 == 0) ? 0.001 : 0.0];
                            break;
                        case 2:
                        case 3:
                            (void)[cache objectForKey:key];
                            break;
                        case 4:
                            [cache removeObjectForKey:key];
                            break;
                        case 5:
                            (void)[cache containsObjectForKey:key];
                            if (i % 40 == 0) [cache removeExpiredObjects];
                            break;
                        case 6:
                            if (i % 50 == 0) cache.countLimit = 8 + (i % 16);
                            if (i % 75 == 0) cache.costLimit = 256 + (i % 512);
                            (void)[cache statisticsSnapshot];
                            break;
                        default:
                            if (i % 90 == 0) [cache removeAllObjects];
                            if (i % 110 == 0) [cache handleMemoryWarning];
                            break;
                    }
                }
            });
        }
        dispatch_group_wait(g, DISPATCH_TIME_FOREVER);
        disk = nil;
        [NSFileManager.defaultManager removeItemAtURL:root error:nil];
        SCCacheStatistics *stats = [cache statisticsSnapshot];
        NSLog(@"[TSan] completed cleanly: %@", stats);
    }
    return 0;
}
OBJC
    xcrun --sdk macosx clang -fobjc-arc -fsanitize=thread -g -O1 -Wall -Wextra -Werror \
      -isysroot "$(xcrun --sdk macosx --show-sdk-path)" \
      -framework Foundation \
      -I"$cache" \
      "$cache/SCLinkedNode.m" \
      "$cache/SCLinkedList.m" \
      "$cache/SCMemoryCacheConfiguration.m" \
      "$cache/SCCacheStatistics.m" \
      "$cache/SCMemoryCache.m" \
      "${disk[@]}" "$output/tsan_runner.m" \
      -o "$tsan_bin"
    "$tsan_bin"
fi
