//
//  AppDelegate.swift
//  BODebugKitExample
//

import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    /// 为新创建的窗口场景提供纯代码配置；示例工程不使用 Main.storyboard。
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        UISceneConfiguration(
            name: "Default Configuration",
            sessionRole: connectingSceneSession.role
        )
    }
}
