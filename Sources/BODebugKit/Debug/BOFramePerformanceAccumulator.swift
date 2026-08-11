//
//  BOFramePerformanceAccumulator.swift
//  BODebugKit
//

import QuartzCore

/// 一段采样窗口内的页面帧性能指标。
struct BOFramePerformanceMetrics {

    /// 采样窗口内的平均实时 FPS。
    let fps: Double

    /// 采样窗口内发生掉帧时，实际帧耗时超出预期帧耗时的累计值，单位为秒。
    let hitchTime: CFTimeInterval

    /// 采样窗口内估算的掉帧总数。
    let droppedFrameCount: Int

    /// 本次采样窗口的实际持续时间，单位为秒。
    let sampleDuration: CFTimeInterval

    /// 方便 UI 展示的毫秒制卡顿时间。
    var hitchTimeMilliseconds: Double {
        hitchTime * 1_000
    }
}

/// 根据连续帧时间戳计算 FPS、累计卡顿时间和估算掉帧数的纯逻辑累加器。
///
/// 该类型不持有 `CADisplayLink`，也不依赖主线程或 UIKit 生命周期。监控器只负责将
/// DisplayLink 的时间戳传入，计算逻辑可以通过 XCTest 构造确定性的 60Hz、120Hz 和卡顿序列。
struct BOFramePerformanceAccumulator {

    /// 一个指标窗口至少持续的时间，默认约 1 秒。
    private let samplingInterval: CFTimeInterval

    /// 当前采样窗口的第一帧时间戳。
    private var sampleStartTimestamp: CFTimeInterval?

    /// 上一帧时间戳，用于计算本次实际帧间隔。
    private var previousTimestamp: CFTimeInterval?

    /// 上一帧预测的刷新周期，用于判断当前回调是否跨越了多个刷新槽位。
    private var previousExpectedFrameDuration: CFTimeInterval?

    /// 当前窗口内实际收到的有效帧间隔数量。
    private var renderedFrameCount = 0

    /// 当前窗口内超过预期刷新周期的累计时间。
    private var accumulatedHitchTime: CFTimeInterval = 0

    /// 当前窗口内估算丢失的总帧数。
    private var accumulatedDroppedFrameCount = 0

    /// 创建帧性能累加器。
    /// - Parameter samplingInterval: 生成一次指标所需的最短窗口长度，必须大于 0。
    init(samplingInterval: CFTimeInterval = 1) {
        precondition(samplingInterval > 0, "samplingInterval must be greater than zero")
        self.samplingInterval = samplingInterval
    }

    /// 记录一帧，并在采样窗口达到目标长度时返回本窗口指标。
    ///
    /// - Parameters:
    ///   - timestamp: 当前帧的单调递增时间戳，通常来自 `CADisplayLink.timestamp`。
    ///   - expectedFrameDuration: 当前帧预期刷新周期，例如 60Hz 为约 1/60 秒。
    /// - Returns: 窗口尚未结束时返回 nil；达到采样时长时返回一次完整指标。
    mutating func recordFrame(
        timestamp: CFTimeInterval,
        expectedFrameDuration: CFTimeInterval
    ) -> BOFramePerformanceMetrics? {
        // 无效刷新周期无法用于估算掉帧；重新建立采样起点，避免污染后续窗口。
        guard expectedFrameDuration > 0 else {
            reset()
            return nil
        }

        guard let sampleStartTimestamp = sampleStartTimestamp,
              let previousTimestamp = previousTimestamp,
              let previousExpectedFrameDuration = previousExpectedFrameDuration,
              previousExpectedFrameDuration > 0 else {
            beginSample(
                at: timestamp,
                expectedFrameDuration: expectedFrameDuration
            )
            return nil
        }

        let actualFrameDuration = timestamp - previousTimestamp

        // 时间戳没有前进通常表示输入异常。保持当前窗口，不把异常值计入帧数或卡顿。
        guard actualFrameDuration > 0 else { return nil }

        renderedFrameCount += 1

        // 比值四舍五入后得到实际耗时覆盖的刷新槽位数：覆盖 3 个槽位表示估算掉 2 帧。
        let occupiedFrameSlots = max(
            Int((actualFrameDuration / previousExpectedFrameDuration).rounded()),
            1
        )
        let droppedFrames = max(occupiedFrameSlots - 1, 0)

        if droppedFrames > 0 {
            accumulatedDroppedFrameCount += droppedFrames
            accumulatedHitchTime += max(
                actualFrameDuration - previousExpectedFrameDuration,
                0
            )
        }

        let sampleDuration = timestamp - sampleStartTimestamp

        if sampleDuration >= samplingInterval {
            let metrics = BOFramePerformanceMetrics(
                fps: Double(renderedFrameCount) / sampleDuration,
                hitchTime: accumulatedHitchTime,
                droppedFrameCount: accumulatedDroppedFrameCount,
                sampleDuration: sampleDuration
            )

            // 当前帧同时作为下一窗口的起点，避免相邻窗口之间产生统计空隙。
            beginSample(
                at: timestamp,
                expectedFrameDuration: expectedFrameDuration
            )
            return metrics
        }

        self.previousTimestamp = timestamp
        self.previousExpectedFrameDuration = expectedFrameDuration
        return nil
    }

    /// 丢弃尚未结束的采样窗口，下一帧会重新作为起点。
    mutating func reset() {
        sampleStartTimestamp = nil
        previousTimestamp = nil
        previousExpectedFrameDuration = nil
        renderedFrameCount = 0
        accumulatedHitchTime = 0
        accumulatedDroppedFrameCount = 0
    }

    /// 使用指定帧建立新采样窗口。
    private mutating func beginSample(
        at timestamp: CFTimeInterval,
        expectedFrameDuration: CFTimeInterval
    ) {
        sampleStartTimestamp = timestamp
        previousTimestamp = timestamp
        previousExpectedFrameDuration = expectedFrameDuration
        renderedFrameCount = 0
        accumulatedHitchTime = 0
        accumulatedDroppedFrameCount = 0
    }
}
