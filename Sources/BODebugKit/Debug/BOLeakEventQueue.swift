//
//  BOLeakEventQueue.swift
//  BODebugKit
//

import Foundation

/// 一次泄漏检测结果的不可变快照。
///
/// 展示层只消费该模型，不再直接依赖原始 `Notification`，因此排队期间的数据不会发生变化。
struct BOLeakEvent: Equatable {

    /// 当前监听周期内用于去重的签名，优先由泄漏对象指针生成。
    let identifier: String

    /// 已格式化、可直接展示或复制的泄漏详情。
    let detail: String

    /// 本次事件对应的本地日志完整路径；创建失败时为 nil。
    let logFilePath: String?
}

/// 负责泄漏事件去重、容量限制和先进先出顺序的纯逻辑队列。
///
/// 该类型不依赖 UIKit，可以在 XCTest 中独立验证重复事件、队列上限和失败重试顺序。
struct BOLeakEventQueue {

    /// 队列最多保留的待展示事件数量。
    let maximumPendingEventCount: Int

    /// 尚未被展示层取走的事件，按照接收时间从早到晚排列。
    private var pendingEvents: [BOLeakEvent] = []

    /// 当前监听周期内已经接收过的签名；事件展示完毕后仍保留，以避免重复弹窗。
    private var receivedEventIdentifiers: Set<String> = []

    /// 当前是否没有待展示事件。
    var isEmpty: Bool {
        pendingEvents.isEmpty
    }

    /// 当前待展示事件数量，主要用于状态判断和自动化测试。
    var count: Int {
        pendingEvents.count
    }

    /// 创建一个有界队列。
    /// - Parameter maximumPendingEventCount: 最大待展示数量，必须大于 0。
    init(maximumPendingEventCount: Int = 20) {
        precondition(
            maximumPendingEventCount > 0,
            "maximumPendingEventCount must be greater than zero"
        )
        self.maximumPendingEventCount = maximumPendingEventCount
    }

    /// 将新事件加入队尾。
    ///
    /// 相同签名在一个监听周期内只接收一次。队列已满时淘汰最早且尚未展示的事件，
    /// 优先保留最近发生的泄漏信息。
    /// - Returns: 事件成功入队时为 true；重复事件被过滤时为 false。
    @discardableResult
    mutating func enqueue(_ event: BOLeakEvent) -> Bool {
        guard receivedEventIdentifiers.insert(event.identifier).inserted else {
            return false
        }

        if pendingEvents.count >= maximumPendingEventCount {
            pendingEvents.removeFirst()
        }
        pendingEvents.append(event)
        return true
    }

    /// 按先进先出顺序取出下一条事件。
    mutating func dequeue() -> BOLeakEvent? {
        guard !pendingEvents.isEmpty else { return nil }
        return pendingEvents.removeFirst()
    }

    /// 将展示失败的事件重新放回队首，以便下次优先重试。
    ///
    /// 如果等待期间队列已达到上限，则淘汰队尾最新事件，确保重试事件和更早进入队列的内容
    /// 仍保持顺序，同时严格维持容量上限。
    mutating func prependForRetry(_ event: BOLeakEvent) {
        if pendingEvents.count >= maximumPendingEventCount {
            pendingEvents.removeLast()
        }
        pendingEvents.insert(event, at: 0)
    }

    /// 清空待展示事件和去重历史，开始一个新的监听周期。
    mutating func removeAll() {
        pendingEvents.removeAll()
        receivedEventIdentifiers.removeAll()
    }
}
