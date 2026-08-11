//
//  BLeakyViewController.swift
//  BODebugKitExample
//

import UIKit
#if canImport(BODebugKit)
import BODebugKit
#endif

/// 用于验证 MLeaksFinder 是否正常工作的示例页面。
///
/// 页面顶部提供一个分段控件，可在运行时切换两种模式：
/// - 「制造泄漏」：安装一个强引用 `self` 的闭包，构成 self → closure → self 循环，
///   页面被 pop 后无法释放，MLeaksFinder 应在约 2 秒后判定为疑似泄漏。
/// - 「正常释放」：安装一个以 `[weak self]` 捕获的闭包，不产生循环，页面可正常释放，
///   用于对照验证检测不会误报。
///
/// 说明：闭包的捕获语义在编译期确定，无法在运行时更改；这里通过在切换时
/// 重新安装不同写法的闭包来实现两种模式的对照。仅用于调试演示。
@MainActor
final class BLeakyViewController: UIViewController {

    /// 当前是否处于「制造泄漏」模式。
    private var shouldLeak = true

    /// 被 self 持有的闭包。泄漏模式下它强引用 self，构成引用循环。
    private var retainedClosure: (() -> Void)?

    /// 演示用计数值，仅用来让闭包对 self 产生实际捕获。
    private var tapCount = 0

    /// 说明当前模式的文字。
    private let hintLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "内存泄漏示例"
        view.backgroundColor = .systemBackground

        configureModeSwitcher()
        configureHintLabel()
        applyCurrentMode()
    }

    /// 根据当前模式安装对应写法的闭包，并刷新提示文字。
    private func applyCurrentMode() {
        if shouldLeak {
            // 泄漏模式：故意不写 [weak self]，让闭包强引用 self，形成引用循环。
            retainedClosure = {
                self.tapCount += 1
            }
        } else {
            // 正常模式：使用 [weak self] 捕获，不产生循环，页面可正常释放。
            retainedClosure = { [weak self] in
                self?.tapCount += 1
            }
        }
        updateHintText()
    }

    /// 分段控件被切换时更新模式并重新安装闭包。
    @objc private func modeChanged(_ sender: UISegmentedControl) {
        shouldLeak = sender.selectedSegmentIndex == 0
        applyCurrentMode()
    }

    // MARK: - UI

    /// 顶部分段控件，用于在「制造泄漏」和「正常释放」之间切换。
    private func configureModeSwitcher() {
        let switcher = UISegmentedControl(items: ["制造泄漏", "正常释放"])
        switcher.translatesAutoresizingMaskIntoConstraints = false
        switcher.selectedSegmentIndex = shouldLeak ? 0 : 1
        switcher.addTarget(self, action: #selector(modeChanged(_:)), for: .valueChanged)
        view.addSubview(switcher)

        NSLayoutConstraint.activate([
            switcher.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24),
            switcher.centerXAnchor.constraint(equalTo: view.centerXAnchor)
        ])
    }

    /// 页面中央的说明文字，指引如何触发检测。
    private func configureHintLabel() {
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        hintLabel.numberOfLines = 0
        hintLabel.textAlignment = .center
        hintLabel.textColor = .label
        hintLabel.font = .preferredFont(forTextStyle: .body)
        hintLabel.adjustsFontForContentSizeCategory = true
        view.addSubview(hintLabel)

        NSLayoutConstraint.activate([
            hintLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hintLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            hintLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            hintLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24)
        ])
    }

    /// 根据当前模式刷新提示文字。
    private func updateHintText() {
        if shouldLeak {
            hintLabel.text = "当前：制造泄漏模式。\n返回上一页后约 2 秒，若检测生效会弹窗提示泄漏。"
        } else {
            hintLabel.text = "当前：正常释放模式。\n返回上一页后页面应正常释放，不会弹出泄漏提示。"
        }
    }
}
