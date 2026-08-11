//
//  BOLeakEventQueueTests.swift
//  BODebugKitExampleTests
//

import XCTest
@testable import BODebugKit

final class BOLeakEventQueueTests: XCTestCase {

    /// 验证不同事件按照接收顺序展示，相同签名只进入队列一次。
    func testQueueUsesFIFOOrderAndRejectsDuplicateIdentifiers() {
        var queue = BOLeakEventQueue(maximumPendingEventCount: 3)

        XCTAssertTrue(queue.enqueue(makeEvent(identifier: "A")))
        XCTAssertTrue(queue.enqueue(makeEvent(identifier: "B")))
        XCTAssertFalse(queue.enqueue(makeEvent(identifier: "A")))
        XCTAssertEqual(queue.count, 2)

        XCTAssertEqual(queue.dequeue()?.identifier, "A")
        XCTAssertEqual(queue.dequeue()?.identifier, "B")
        XCTAssertTrue(queue.isEmpty)
    }

    /// 验证超过容量时淘汰最早的待展示事件，并严格保持配置的数量上限。
    func testQueueKeepsMostRecentEventsWhenCapacityIsExceeded() {
        var queue = BOLeakEventQueue(maximumPendingEventCount: 3)

        for identifier in ["1", "2", "3", "4", "5"] {
            queue.enqueue(makeEvent(identifier: identifier))
        }

        XCTAssertEqual(queue.count, 3)
        XCTAssertEqual(queue.dequeue()?.identifier, "3")
        XCTAssertEqual(queue.dequeue()?.identifier, "4")
        XCTAssertEqual(queue.dequeue()?.identifier, "5")
    }

    /// 验证展示失败的事件回到队首；队列已满时也不会突破容量限制。
    func testRetryEventReturnsToFrontWithoutExceedingCapacity() throws {
        var queue = BOLeakEventQueue(maximumPendingEventCount: 3)
        ["1", "2", "3"].forEach { queue.enqueue(makeEvent(identifier: $0)) }

        let presentingEvent = try XCTUnwrap(queue.dequeue())
        queue.enqueue(makeEvent(identifier: "4"))
        queue.prependForRetry(presentingEvent)

        XCTAssertEqual(queue.count, 3)
        XCTAssertEqual(queue.dequeue()?.identifier, "1")
        XCTAssertEqual(queue.dequeue()?.identifier, "2")
        XCTAssertEqual(queue.dequeue()?.identifier, "3")
    }

    /// 验证停止监听后的清理会同时重置队列和去重历史。
    func testRemoveAllStartsANewDeduplicationCycle() {
        var queue = BOLeakEventQueue(maximumPendingEventCount: 3)
        let event = makeEvent(identifier: "A")

        XCTAssertTrue(queue.enqueue(event))
        queue.removeAll()
        XCTAssertTrue(queue.isEmpty)
        XCTAssertTrue(queue.enqueue(event))
    }

    private func makeEvent(identifier: String) -> BOLeakEvent {
        BOLeakEvent(
            identifier: identifier,
            detail: "detail-\(identifier)",
            logFilePath: "/tmp/\(identifier).log"
        )
    }
}
