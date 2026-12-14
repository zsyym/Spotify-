//
//  SCLinkedNode.h
//  Spotify
//
//  Created by MacBook Air on 2026/12/8.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 表示永不过期的哨兵时间戳常量（<= 0 均视为永不过期）。
FOUNDATION_EXPORT NSTimeInterval const SCLinkedNodeNoExpiration;

@interface SCLinkedNode<KeyType : id <NSCopying>, ObjectType> : NSObject

/// 缓存键（不可变副本；哨兵节点的 key 为 nil）。
@property (nonatomic, copy, readonly, nullable) KeyType key;

/// 缓存值（更新同一 key 时可原地替换；哨兵节点的 value 为 nil）。
@property (nonatomic, strong, nullable) ObjectType value;

/// 业务估算成本权重（字节数或自定义单位，不代表精确堆内存占用）。
@property (nonatomic, assign) NSUInteger cost;

/// 过期截止时间（单调时钟时间戳；<= 0 表示永不过期）。
@property (nonatomic, assign) NSTimeInterval expirationTime;

/// 前驱节点（weak 防止双向链表循环引用）。
@property (nonatomic, weak, nullable) SCLinkedNode<KeyType, ObjectType> *prev;

/// 后继节点（strong 维持链表向后所有权）。
@property (nonatomic, strong, nullable) SCLinkedNode<KeyType, ObjectType> *next;

/// 是否为虚拟头尾哨兵节点（key == nil）。
@property (nonatomic, assign, readonly, getter=isSentinel) BOOL sentinel;

/// 创建用于双向链表边界保护的哨兵节点。
+ (instancetype)sentinelNode;

/// 指定初始化方法：创建完整缓存节点。
- (instancetype)initWithKey:(nullable KeyType)key
                      value:(nullable ObjectType)value
                       cost:(NSUInteger)cost
             expirationTime:(NSTimeInterval)expirationTime NS_DESIGNATED_INITIALIZER;

/// 便捷初始化方法：创建无成本、永不过期的普通缓存节点。
- (instancetype)initWithKey:(KeyType)key value:(ObjectType)value;

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

/// 判断当前节点在指定单调时间戳下是否已过期。
- (BOOL)isExpiredAtTime:(NSTimeInterval)currentTime;

@end

NS_ASSUME_NONNULL_END
