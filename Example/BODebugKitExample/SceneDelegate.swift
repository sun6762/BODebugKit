//
//  SceneDelegate.swift
//  BODebugKitExample
//

import UIKit

#if canImport(BODebugKit)
import BODebugKit
#endif

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let homeViewController = HomeViewController()
        let navigationController = UINavigationController(
            rootViewController: homeViewController
        )

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = navigationController
        window.makeKeyAndVisible()
        self.window = window

        // BODebugKit 只存在于 Debug 配置。显示悬浮球后会自动启动性能采样，
        // 同时监听 MLeaksFinder 的检测结果并展示疑似泄漏弹窗。
        #if canImport(BODebugKit)
        BODebugBubble.shared.show(in: windowScene)
        #endif
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        guard let windowScene = scene as? UIWindowScene else { return }

        #if canImport(BODebugKit)
        BODebugBubble.shared.hide(in: windowScene)
        #endif
    }
}
