//
//  BOFramePerformanceAccumulatorTests.swift
//  BODebugKitExampleTests
//

import XCTest
@testable import BODebugKit

final class BOFramePerformanceAccumulatorTests: XCTestCase {

    /// 验证稳定 60Hz 输入在 1 秒窗口内得到 60 FPS，且不产生卡顿和掉帧。
    func testStable60HzFramesProduceExpectedMetrics() throws {
        var accumulator = BOFramePerformanceAccumulator(samplingInterval: 1)
        let frameDuration = 1.0 / 60.0
        var metrics: BOFramePerformanceMetrics?

        for frameIndex in 0...60 {
            if let currentMetrics = accumulator.recordFrame(
                timestamp: Double(frameIndex) * frameDuration,
                expectedFrameDuration: frameDuration
            ) {
                metrics = currentMetrics
            }
        }

        let resolvedMetrics = try XCTUnwrap(metrics)
        XCTAssertEqual(resolvedMetrics.fps, 60, accuracy: 0.001)
        XCTAssertEqual(resolvedMetrics.sampleDuration, 1, accuracy: 0.001)
        XCTAssertEqual(resolvedMetrics.hitchTime, 0, accuracy: 0.000_001)
        XCTAssertEqual(resolvedMetrics.droppedFrameCount, 0)
    }

    /// 验证 ProMotion 设备常见的稳定 120Hz 输入不会被固定按照 60Hz 计算。
    func testStable120HzFramesProduceExpectedMetrics() throws {
        var accumulator = BOFramePerformanceAccumulator(samplingInterval: 1)
        let frameDuration = 1.0 / 120.0
        var metrics: BOFramePerformanceMetrics?

        for frameIndex in 0...120 {
            if let currentMetrics = accumulator.recordFrame(
                timestamp: Double(frameIndex) * frameDuration,
                expectedFrameDuration: frameDuration
            ) {
                metrics = currentMetrics
            }
        }

        let resolvedMetrics = try XCTUnwrap(metrics)
        XCTAssertEqual(resolvedMetrics.fps, 120, accuracy: 0.001)
        XCTAssertEqual(resolvedMetrics.hitchTime, 0, accuracy: 0.000_001)
        XCTAssertEqual(resolvedMetrics.droppedFrameCount, 0)
    }

    /// 验证一次跨越 3 个刷新槽位的卡顿被估算为掉 2 帧。
    func testLongFrameAccumulatesHitchTimeAndDroppedFrames() throws {
        let frameDuration = 1.0 / 60.0
        var accumulator = BOFramePerformanceAccumulator(
            samplingInterval: frameDuration * 4
        )

        XCTAssertNil(
            accumulator.recordFrame(
                timestamp: 0,
                expectedFrameDuration: frameDuration
            )
        )
        XCTAssertNil(
            accumulator.recordFrame(
                timestamp: frameDuration,
                expectedFrameDuration: frameDuration
            )
        )

        let metrics = try XCTUnwrap(
            accumulator.recordFrame(
                timestamp: frameDuration * 4,
                expectedFrameDuration: frameDuration
            )
        )

        XCTAssertEqual(metrics.fps, 30, accuracy: 0.001)
        XCTAssertEqual(metrics.droppedFrameCount, 2)
        XCTAssertEqual(metrics.hitchTime, frameDuration * 2, accuracy: 0.000_001)
    }

    /// 验证 reset 会完全丢弃未完成窗口，避免前后台切换时间被计算成卡顿。
    func testResetStartsANewSamplingWindow() throws {
        var accumulator = BOFramePerformanceAccumulator(samplingInterval: 1)

        XCTAssertNil(accumulator.recordFrame(timestamp: 0, expectedFrameDuration: 0.5))
        accumulator.reset()
        XCTAssertNil(accumulator.recordFrame(timestamp: 10, expectedFrameDuration: 0.5))

        let metrics = try XCTUnwrap(
            accumulator.recordFrame(timestamp: 11, expectedFrameDuration: 0.5)
        )
        XCTAssertEqual(metrics.fps, 1, accuracy: 0.001)
        XCTAssertEqual(metrics.droppedFrameCount, 1)
        XCTAssertEqual(metrics.hitchTime, 0.5, accuracy: 0.000_001)
    }
}
