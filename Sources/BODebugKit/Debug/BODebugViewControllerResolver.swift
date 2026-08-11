//
//  BODebugViewControllerResolver.swift
//  BODebugKit
//

import UIKit

/// 查找业务窗口和当前实际展示控制器的统一工具。
///
/// 悬浮球使用独立调试窗口，不能依赖全局 keyWindow，否则多 Scene 环境下可能跳转到
/// 另一个场景。Scene App 会优先使用指定场景的业务窗口；旧 AppDelegate App 则回退到
/// AppDelegate 持有的主窗口。
@MainActor
enum BODebugViewControllerResolver {

    /// 返回指定场景当前最适合承载 push、present 或调试弹窗的业务控制器。
    static func topBusinessViewController(in windowScene: UIWindowScene) -> UIViewController? {
        guard let rootViewController = businessWindow(in: windowScene)?.rootViewController else {
            return nil
        }
        return topViewController(from: rootViewController)
    }

    /// 从前台活跃场景或旧 AppDelegate 主窗口中选择当前业务控制器，供没有明确上下文的场景使用。
    static func topBusinessViewControllerInForeground() -> UIViewController? {
        let activeScenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }

        // 多窗口场景下优先选择仍持有 keyWindow 的场景。
        if let keyWindowScene = activeScenes.first(where: { scene in
            scene.windows.contains { window in
                window.isKeyWindow && !(window is BODebugPassthroughWindow)
            }
        }) {
            return topBusinessViewController(in: keyWindowScene)
        }

        // 没有 keyWindow 时只在其他前台活跃场景中降级查找，不回退到后台场景。
        for scene in activeScenes {
            if let viewController = topBusinessViewController(in: scene) {
                return viewController
            }
        }

        if let legacyRootViewController = legacyBusinessWindow()?.rootViewController {
            return topViewController(from: legacyRootViewController)
        }

        return nil
    }

    /// 旧 AppDelegate 生命周期中的业务主窗口。
    static func legacyBusinessWindow() -> UIWindow? {
        guard let window = UIApplication.shared.delegate?.window ?? nil,
              !(window is BODebugPassthroughWindow),
              window.rootViewController != nil,
              !window.isHidden,
              window.alpha > 0 else {
            return nil
        }

        return window
    }

    /// 在指定 Scene 中选择业务窗口，排除悬浮球自己的调试窗口。
    private static func businessWindow(in windowScene: UIWindowScene) -> UIWindow? {
        let businessWindows = windowScene.windows.filter { window in
            !(window is BODebugPassthroughWindow) && window.rootViewController != nil
        }

        if let keyWindow = businessWindows.first(where: \.isKeyWindow) {
            return keyWindow
        }

        // 业务主窗口通常位于 normal 层级；优先选择可见且可交互的窗口。
        if let normalWindow = businessWindows.first(where: { window in
            !window.isHidden && window.alpha > 0 && window.windowLevel == .normal
        }) {
            return normalWindow
        }

        return businessWindows.first(where: { !$0.isHidden && $0.alpha > 0 })
    }

    /// 递归处理系统常用容器，返回当前真正可见的控制器。
    private static func topViewController(from viewController: UIViewController) -> UIViewController {
        if let presented = viewController.presentedViewController,
           !presented.isBeingDismissed {
            return topViewController(from: presented)
        }

        if let navigationController = viewController as? UINavigationController,
           let visibleViewController = navigationController.visibleViewController {
            return topViewController(from: visibleViewController)
        }

        if let tabBarController = viewController as? UITabBarController,
           let selectedViewController = tabBarController.selectedViewController {
            return topViewController(from: selectedViewController)
        }

        if let splitViewController = viewController as? UISplitViewController {
            let visibleViewController = splitViewController.viewControllers.last(where: {
                $0.viewIfLoaded?.window != nil
            }) ?? splitViewController.viewControllers.last

            if let visibleViewController {
                return topViewController(from: visibleViewController)
            }
        }

        // 为自定义容器提供兜底：只进入当前 View 确实位于窗口上的子控制器。
        if let visibleChild = viewController.children.last(where: {
            $0.viewIfLoaded?.window != nil
        }) {
            return topViewController(from: visibleChild)
        }

        return viewController
    }
}
