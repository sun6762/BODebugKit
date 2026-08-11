//
//  BODebugPassthroughWindow.swift
//  MyApp2
//

import UIKit

/// 承载调试悬浮球的专用窗口。
///
/// 该窗口覆盖整个屏幕并浮于业务窗口之上，但只有命中其 `rootViewController` 视图上
/// 实际子视图（即悬浮球）的触摸才会被消费，其余区域的触摸全部穿透到下方业务窗口，
/// 因此不会拦截正常的 App 交互。
@MainActor
final class BODebugPassthroughWindow: UIWindow {

    /// 命中测试：仅当触摸落在 rootViewController 视图的某个子视图上时才响应，
    /// 否则返回 nil 让事件穿透到下方窗口。
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hitView = super.hitTest(point, with: event) else {
            return nil
        }

        // 菜单等模态页面弹出期间，本窗口需要正常接收全部触摸，不能穿透，
        // 否则用户无法与调试菜单交互。
        if rootViewController?.presentedViewController != nil {
            return hitView
        }

        // 命中的是窗口根视图本身（空白区域），视为穿透。
        if hitView == rootViewController?.view {
            return nil
        }

        return hitView
    }
}
