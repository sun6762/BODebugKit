//
//  BODebugBubble.swift
//  BODebugKit
//

import UIKit

/// 调试悬浮球的对外入口。
///
/// 通过一个覆盖全屏、可穿透的专用窗口承载悬浮球，使其浮于业务界面之上、
/// 随页面切换始终可见，且不干扰正常的 App 交互。
///
/// 典型用法（建议仅在 Debug 构建调用）：
/// ```swift
/// // 在场景连接后展示
/// BODebugBubble.shared.show(in: windowScene)
/// // 需要隐藏时
/// BODebugBubble.shared.hide()
/// ```
@MainActor
public final class BODebugBubble {

    /// 全局共享入口。
    public static let shared = BODebugBubble()

    /// 旧 AppDelegate 生命周期下没有 UIWindowScene，用固定标识管理唯一悬浮球窗口。
    private static let legacyContextIdentifier = "BODebugKit.LegacyAppDelegateWindow"

    /// 单个 UIWindowScene 对应的悬浮球窗口和视图。
    private struct BubbleContext {
        let window: BODebugPassthroughWindow
        let bubbleView: BODebugBubbleView
    }

    /// 使用 Scene Session 标识管理多个悬浮球，避免把同一个 UIWindow 在 Scene 之间移动。
    private var contexts: [String: BubbleContext] = [:]

    /// 场景断开时自动释放对应悬浮球的通知观察者。
    private var sceneDisconnectObserver: NSObjectProtocol?

    /// 自定义悬浮球点击行为。
    ///
    /// 参数为业务窗口当前最顶层的控制器，调用方可自行 `push` 或 `present` 到目标页面。
    /// 未设置时点击走默认逻辑：弹出内置调试菜单。可在 `show` 之前或之后设置。
    public var onTap: ((UIViewController) -> Void)? {
        didSet {
            for context in contexts.values {
                context.bubbleView.onTap = onTap
            }
        }
    }

    private init() {
        sceneDisconnectObserver = NotificationCenter.default.addObserver(
            forName: UIScene.didDisconnectNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let windowScene = notification.object as? UIWindowScene else { return }
            Task { @MainActor in
                self?.hide(in: windowScene)
            }
        }
    }

    deinit {
        if let sceneDisconnectObserver {
            NotificationCenter.default.removeObserver(sceneDisconnectObserver)
        }
    }

    /// 悬浮球当前是否正在显示。
    public var isVisible: Bool {
        contexts.values.contains { !$0.window.isHidden }
    }

    /// 在指定的窗口场景中显示悬浮球。
    ///
    /// 重复调用不会创建多个悬浮球：已显示时仅确保窗口可见并置于最前。
    /// - Parameter windowScene: 悬浮球所属的窗口场景，通常来自 `SceneDelegate`。
    public func show(in windowScene: UIWindowScene) {
        // MLeaksFinder 的方法交换会在 Debug 模块加载时自动完成；这里同时启动泄漏通知监听，
        // 确保发现疑似泄漏后无需业务方额外配置即可展示提示弹窗。
        BOLeakAlertPresenter.shared.startObserving()

        let sceneIdentifier = windowScene.session.persistentIdentifier

        // 当前 Scene 已存在悬浮球时直接复用，不影响其他 Scene 的窗口。
        if let context = contexts[sceneIdentifier] {
            context.window.isHidden = false
            return
        }

        let window = BODebugPassthroughWindow(windowScene: windowScene)
        contexts[sceneIdentifier] = makeContext(for: window)
    }

    /// 在当前活跃的前台窗口场景中显示悬浮球。
    ///
    /// 便捷入口会优先自动选取处于前台的 `UIWindowScene`；如果宿主 App 使用旧版
    /// AppDelegate 生命周期且没有 Scene，则回退到 AppDelegate 持有的主窗口。
    /// 需要精确指定场景时请使用 `show(in:)`。
    public func show() {
        if let windowScene = Self.activeWindowScene() {
            show(in: windowScene)
            return
        }

        showInLegacyApplicationWindow()
    }

    /// 隐藏并销毁所有 Scene 中的悬浮球窗口，释放相关采样资源。
    ///
    /// 悬浮球视图离开窗口时会自动停止性能采样（见 `BODebugBubbleView.didMoveToWindow`）。
    public func hide() {
        let existingContexts = Array(contexts.values)
        contexts.removeAll()

        for context in existingContexts {
            context.window.isHidden = true
            context.window.rootViewController = nil
        }
    }

    /// 只隐藏并释放指定 Scene 中的悬浮球。
    /// - Parameter windowScene: 需要移除调试悬浮球的窗口场景。
    public func hide(in windowScene: UIWindowScene) {
        let sceneIdentifier = windowScene.session.persistentIdentifier
        guard let context = contexts.removeValue(forKey: sceneIdentifier) else { return }

        context.window.isHidden = true
        context.window.rootViewController = nil
    }

    /// 在未启用 UIScene 的旧 AppDelegate 生命周期中显示悬浮球。
    private func showInLegacyApplicationWindow() {
        guard let businessWindow = BODebugViewControllerResolver.legacyBusinessWindow() else {
            return
        }

        BOLeakAlertPresenter.shared.startObserving()

        if let context = contexts[Self.legacyContextIdentifier] {
            context.window.isHidden = false
            return
        }

        let window = BODebugPassthroughWindow(frame: businessWindow.bounds)
        window.screen = businessWindow.screen
        contexts[Self.legacyContextIdentifier] = makeContext(for: window)
    }

    /// 创建并配置承载悬浮球的调试窗口上下文。
    private func makeContext(for window: BODebugPassthroughWindow) -> BubbleContext {
        let hostViewController = UIViewController()
        hostViewController.view.backgroundColor = .clear

        let bubble = BODebugBubbleView()
        bubble.onTap = onTap
        hostViewController.view.addSubview(bubble)

        window.rootViewController = hostViewController
        // 浮于业务窗口之上；使用比常规告警略低的层级，避免遮挡系统弹窗。
        window.windowLevel = .alert - 1
        window.backgroundColor = .clear
        window.isHidden = false

        return BubbleContext(window: window, bubbleView: bubble)
    }

    /// 查找当前处于前台活跃状态的窗口场景。
    private static func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }

        // 没有前台活跃场景时不展示，避免把调试窗口附着到后台或已断开的 Scene。
        return scenes.first { $0.activationState == .foregroundActive }
    }
}
