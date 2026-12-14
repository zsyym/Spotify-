//
//  SCLinkedList.h
//  Spotify
//
//  Created by MacBook Air on 2026/12/8.
//

#import <Foundation/Foundation.h>
#import "SCLinkedNode.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCLinkedList<KeyType : id <NSCopying>, ObjectType> : NSObject

@property (nonatomic, assign, readonly) NSUInteger count;  // 当前有效节点的数量

@property (nonatomic, assign, readonly, getter=isEmpty) BOOL empty;

@property (nonatomic, strong, readonly, nullable) SCLinkedNode<KeyType, ObjectType> *firstNode;  // 真实头节点

@property (nonatomic, strong, readonly, nullable) SCLinkedNode<KeyType, ObjectType> *lastNode;  // 真实尾节点

- (BOOL)insertNodeAtHead:(SCLinkedNode<KeyType, ObjectType> *)node;  // 头插(MRU端)

- (BOOL)insertNodeAtTail:(SCLinkedNode<KeyType, ObjectType> *)node;  // 尾插(LRU端)

- (BOOL)removeNode:(SCLinkedNode<KeyType, ObjectType> *)node;  // 删除节点

- (BOOL)moveNodeToHead:(SCLinkedNode<KeyType, ObjectType> *)node;  // 将已在链表中的节点插入头节点

- (nullable SCLinkedNode<KeyType, ObjectType> *)removeTailNode;  // 删除并返回当前尾节点

- (void)removeAllNodes;

@end

NS_ASSUME_NONNULL_END
