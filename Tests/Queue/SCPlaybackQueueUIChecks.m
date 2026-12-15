#import <UIKit/UIKit.h>
#import "SCPlaybackManager.h"
#import "SCPlaybackQueueViewController.h"
#import "SCPlaybackQueueView.h"

@interface SCQueueUIResourceProvider : NSObject <SCResourceProviding>
@end
@implementation SCQueueUIResourceProvider
- (NSURLSessionTask *)resourceForTrack:(NSString *)trackID
                               quality:(SCAudioQuality)quality
                            completion:(SCResourceCompletion)completion {
    NSCAssert(NO, @"本地 UI 测试不应请求音频资源");
    return nil;
}
@end

// 使用实际 UIKit 数据源/代理验证批量更新计数；不替代手势与视觉验收。
int main(void) {
    @autoreleasepool {
        SCPlaybackManager *manager =
            [[SCPlaybackManager alloc] initWithResourceProvider:[SCQueueUIResourceProvider new]];
        NSMutableArray *tracks = [NSMutableArray new];
        for (NSUInteger i = 0; i < 5; i++) {
            SCTrack *track = [SCTrack new];
            track.identifier = [NSString stringWithFormat:@"local-queue-test-%lu", (unsigned long)i];
            track.title = track.identifier;
            [tracks addObject:track];
        }
        [manager playQueue:tracks atIndex:0 source:@"queue-ui-test"];
        SCPlaybackQueueViewController *controller =
            [[SCPlaybackQueueViewController alloc] initWithPlaybackManager:manager];
        [controller loadViewIfNeeded];
        SCPlaybackQueueView *view = (SCPlaybackQueueView *)controller.view;
        UITableView *table = view.tableView;
        [table reloadData];
        NSCAssert([table numberOfRowsInSection:0] == 1 && [table numberOfRowsInSection:2] == 4, @"初始分区");
        [manager addTrack:tracks[1] playNext:YES];
        [manager addTrack:tracks[1] playNext:YES];
        NSCAssert([table numberOfRowsInSection:1] == 2, @"重复优先条目");
        [table.dataSource tableView:table
                 commitEditingStyle:UITableViewCellEditingStyleDelete
                  forRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
        NSCAssert([table numberOfRowsInSection:1] == 1, @"优先条目局部删除");
        [table.dataSource tableView:table
                 commitEditingStyle:UITableViewCellEditingStyleDelete
                  forRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:2]];
        NSCAssert([table numberOfRowsInSection:2] == 3, @"普通条目局部删除");
        NSString *moved = manager.queueSnapshot.upcomingItems[1].queueItemID;
        [table.dataSource tableView:table
                 moveRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:2]
                        toIndexPath:[NSIndexPath indexPathForRow:2 inSection:2]];
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        NSCAssert([manager.queueSnapshot.upcomingItems.lastObject.queueItemID isEqual:moved], @"排序到末尾");
        [manager clearUpcomingQueue];
        NSCAssert([table numberOfRowsInSection:1] == 0 && [table numberOfRowsInSection:2] == 0, @"清空后续");
        [manager stop];
        NSCAssert(!view.emptyLabel.hidden && [table numberOfRowsInSection:0] == 0, @"空队列");
        [manager playQueue:tracks atIndex:0 source:@"history-ui-test"];
        [manager addTrack:tracks[4] playNext:YES];
        [manager skipBy:1];
        [manager skipBy:1];
        [manager skipBy:-1];
        [manager addTrack:tracks[3] playNext:YES];
        NSCAssert([table numberOfRowsInSection:1] == 0, @"历史重播先于新优先项");
        [table.dataSource tableView:table
                 commitEditingStyle:UITableViewCellEditingStyleDelete
                  forRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:2]];
        NSCAssert([table numberOfRowsInSection:1] == 1, @"分区边界变化安全重载");
        [manager stop];
        puts("Queue UIKit data-source, deletion, reorder and empty-state checks passed.");
    }
    return 0;
}
