//
//  SCLinkedList.m
//  Spotify
//
//  Created by MacBook Air on 2026/12/8.
//

#import "SCLinkedList.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCLinkedList ()

@property (nonatomic, strong) SCLinkedNode *head;
@property (nonatomic, strong) SCLinkedNode *tail;
@property (nonatomic, assign, readwrite) NSUInteger count;

@end

@implementation SCLinkedList

#pragma mark - Lifecycle

- (instancetype)init {
    self = [super init];
    if (self) {
        _head = [SCLinkedNode sentinelNode];
        _tail = [SCLinkedNode sentinelNode];
        _head.next = _tail;
        _tail.prev = _head;
        _count = 0;
    }
    return self;
}

- (void)dealloc {
    SCLinkedNode *current = _head;
    while (current) {
        SCLinkedNode *next = current.next;
        current.prev = nil;
        current.next = nil;
        current = next;
    }
}

#pragma mark - Public Methods

- (BOOL)insertNodeAtHead:(SCLinkedNode *)node {
    if (!node || node.isSentinel || node.prev != nil || node.next != nil) {
        return NO;
    }
    SCLinkedNode *first = self.head.next;
    node.prev = self.head;
    node.next = first;
    self.head.next = node;
    first.prev = node;
    self.count++;
    return YES;
}

- (BOOL)insertNodeAtTail:(SCLinkedNode *)node {
    if (!node || node.isSentinel || node.prev != nil || node.next != nil) {
        return NO;
    }
    SCLinkedNode *last = self.tail.prev;
    if (!last) {
        return NO;
    }
    node.prev = last;
    node.next = self.tail;
    self.tail.prev = node;
    last.next = node;
    self.count++;
    return YES;
}

- (BOOL)removeNode:(SCLinkedNode *)node {
    if (!node || node.isSentinel) {
        return NO;
    }
    // 局部强引用保护 target、prev、next，防止修改 prev.next 时 target 引用计数归零被提前释放。
    SCLinkedNode *target = node;
    SCLinkedNode *prev = target.prev;
    SCLinkedNode *next = target.next;
    if (!prev || !next || prev.next != target || next.prev != target) {
        return NO;
    }
    prev.next = next;
    next.prev = prev;
    target.prev = nil;
    target.next = nil;
    if (self.count > 0) {
        self.count--;
    }
    return YES;
}

- (BOOL)moveNodeToHead:(SCLinkedNode *)node {
    if (!node || node.isSentinel) {
        return NO;
    }
    SCLinkedNode *target = node;  // 防止被提前 dealloc
    if (target == self.head.next) {
        return YES;
    }
    if (![self removeNode:target]) {
        return NO;  // 防止是游离节点,保证是在链表中的节点
    }
    return [self insertNodeAtHead:target];
}

- (nullable SCLinkedNode *)removeTailNode {
    SCLinkedNode *tailNode = self.tail.prev;
    if (!tailNode || tailNode == self.head) {
        return nil;
    }
    [self removeNode:tailNode];
    return tailNode;
}

- (void)removeAllNodes {
    // 先将链表头尾恢复为空链一致状态，再迭代断开被移除节点的强引用链。
    SCLinkedNode *current = self.head.next;
    self.head.next = self.tail;
    self.tail.prev = self.head;
    self.count = 0;

    while (current && current != self.tail) {
        SCLinkedNode *next = current.next;
        current.prev = nil;
        current.next = nil;
        current = next;
    }
}

#pragma mark - Getters

- (BOOL)isEmpty {
    return self.count == 0;
}

- (nullable SCLinkedNode *)firstNode {
    SCLinkedNode *first = self.head.next;
    return (first && first != self.tail) ? first : nil;
}

- (nullable SCLinkedNode *)lastNode {
    SCLinkedNode *last = self.tail.prev;
    return (last && last != self.head) ? last : nil;
}
@end

NS_ASSUME_NONNULL_END
