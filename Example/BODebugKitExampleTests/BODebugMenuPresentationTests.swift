//
//  BODebugMenuPresentationTests.swift
//  BODebugKitExampleTests
//

import UIKit
import XCTest
@testable import BODebugKit

@MainActor
final class BODebugMenuPresentationTests: XCTestCase {

    /// 业务 Alert 位于最顶层时必须拒绝继续弹出全屏调试菜单。
    func testAlertControllerCannotPresentDebugMenu() {
        let alert = UIAlertController(
            title: "Business Alert",
            message: nil,
            preferredStyle: .alert
        )

        XCTAssertFalse(BODebugBubbleView.canPresentDefaultDebugMenu(from: alert))
    }

    /// 尚未进入窗口的控制器不具备稳定的模态展示条件。
    func testDetachedViewControllerCannotPresentDebugMenu() {
        let viewController = UIViewController()
        viewController.loadViewIfNeeded()

        XCTAssertFalse(BODebugBubbleView.canPresentDefaultDebugMenu(from: viewController))
    }

    /// 已经进入可见窗口且没有其他 presented controller 时允许展示调试菜单。
    func testVisibleIdleViewControllerCanPresentDebugMenu() {
        let window = UIWindow(frame: UIScreen.main.bounds)
        let viewController = UIViewController()
        window.rootViewController = viewController
        window.isHidden = false
        viewController.loadViewIfNeeded()

        XCTAssertTrue(BODebugBubbleView.canPresentDefaultDebugMenu(from: viewController))

        window.isHidden = true
    }
}
