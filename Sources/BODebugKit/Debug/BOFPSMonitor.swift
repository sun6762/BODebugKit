//
//  BOFPSMonitor.swift
//  MyApp2
//

import QuartzCore
import UIKit

/// 基于 CADisplayLink 的页面 FPS 检测器。
///
/// CADisplayLink 会在屏幕准备刷新时回调。检测器统计约一秒内收到的回调次数，
/// 再除以实际经过的时间，得到这一时间窗口内的平均 FPS。
@MainActor
final class BOFPSMonitor: NSObject {

    typealias FPSHandler = (Double) -> Void

    /// 全局共享的 FPS 检测器。
    static let shared = BOFPSMonitor()

    /// 每次计算出新的 FPS 后，在主线程调用该闭包。
    var fpsHandler: FPSHandler?

    /// 最近一次计算得到的 FPS。
    private(set) var fps = 0.0

    /// 驱动逐帧回调的 DisplayLink；非空表示检测正在运行。
    private var displayLink: CADisplayLink?

    /// 当前采样窗口内每一帧的时间戳。
    private var frames: [CFTimeInterval] = []

    private override init() {
        super.init()
    }

    /// 开始检测 FPS。
    ///
    /// 重复调用不会创建多个 CADisplayLink。DisplayLink 被添加到主 RunLoop 的
    /// common mode，页面发生滚动等 RunLoop mode 切换时仍可继续采样。
    func start() {
        guard displayLink == nil else { return }

        fps = 0
        frames.removeAll(keepingCapacity: true)

        let displayLink = CADisplayLink(target: self, selector: #selector(frameRefreshed(_:)))
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
    }

    /// 停止检测并释放 DisplayLink。
    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        frames.removeAll(keepingCapacity: false)
    }

    /// 接收屏幕逐帧刷新回调，并按约一秒的时间窗口计算平均 FPS。
    @objc private func frameRefreshed(_ displayLink: CADisplayLink) {
        // 第一帧只作为本次采样窗口的起始时间，不立即计算 FPS。
        guard let firstTimestamp = frames.first else {
            frames.append(displayLink.timestamp)
            return
        }

        let elapsedTime = displayLink.timestamp - firstTimestamp

        if elapsedTime > 1 {
            // frames 中保存的是起始帧至当前帧之前的帧数，除以实际耗时得到平均 FPS。
            fps = Double(frames.count) / elapsedTime
            fpsHandler?(fps)

            // 清空上一采样窗口；当前帧会在下方成为新窗口的起始帧。
            frames.removeAll(keepingCapacity: true)
        }

        frames.append(displayLink.timestamp)
    }
}

// MARK: - Enhanced Frame Performance Monitor

/// 同时检测实时 FPS、卡顿时间和掉帧数的增强监控器。
///
/// 该类型独立于上方原有的 `BOFPSMonitor`，不会改变其方法或计算方式。
/// 每约一秒生成一次 `BOFramePerformanceMetrics`，并在主线程通过闭包回调。
@MainActor
final class BOFramePerformanceMonitor: NSObject {

    typealias MetricsHandler = (BOFramePerformanceMetrics) -> Void

    /// 全局共享的增强帧性能监控器。
    static let shared = BOFramePerformanceMonitor()

    /// 每次完成一个采样窗口后调用。
    var metricsHandler: MetricsHandler?

    /// 最近一次生成的指标；首次完成采样前为 `nil`。
    private(set) var latestMetrics: BOFramePerformanceMetrics?

    /// 当前正在使用增强监控器的悬浮球数量；多 Scene 共用一个 CADisplayLink。
    private var activeClientCount = 0

    private var displayLink: CADisplayLink?

    /// 独立保存帧时间序列的纯逻辑累加器，便于在 XCTest 中验证计算边界。
    private var metricsAccumulator = BOFramePerformanceAccumulator()

    private override init() {
        super.init()
    }

    /// 开始增强帧性能检测。
    func start() {
        activeClientCount += 1
        guard displayLink == nil else { return }

        latestMetrics = nil
        resetSample()

        let displayLink = CADisplayLink(target: self, selector: #selector(frameRefreshed(_:)))
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
    }

    /// 停止检测并释放 DisplayLink 和生命周期监听。
    func stop() {
        guard activeClientCount > 0 else { return }
        activeClientCount -= 1

        // 仍有其他 Scene 的悬浮球正在展示时继续共用当前 DisplayLink。
        guard activeClientCount == 0 else { return }

        displayLink?.invalidate()
        displayLink = nil
        resetSample()

        NotificationCenter.default.removeObserver(
            self,
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.removeObserver(
            self,
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
    }

    /// 逐帧计算实际帧间隔，并与上一帧预测的刷新间隔进行比较。
    @objc private func frameRefreshed(_ displayLink: CADisplayLink) {
        let timestamp = displayLink.timestamp
        let targetFrameDuration = displayLink.targetTimestamp - timestamp
        let expectedFrameDuration = targetFrameDuration > 0
            ? targetFrameDuration
            : displayLink.duration

        if let metrics = metricsAccumulator.recordFrame(
            timestamp: timestamp,
            expectedFrameDuration: expectedFrameDuration
        ) {
            latestMetrics = metrics
            metricsHandler?(metrics)
        }
    }

    /// 进入后台后暂停 DisplayLink，并丢弃未完成的采样窗口。
    @objc private func applicationDidEnterBackground() {
        displayLink?.isPaused = true
        resetSample()
    }

    /// 回到前台时从新的时间点开始采样，避免把后台停留时间计算为卡顿。
    @objc private func applicationWillEnterForeground() {
        resetSample()
        displayLink?.isPaused = false
    }

    /// 清空尚未完成的采样窗口。
    private func resetSample() {
        metricsAccumulator.reset()
    }
}
