//
//  HomeViewController.swift
//  BODebugKitExample
//

import UIKit

/// 示例首页，提供能够直观看到悬浮球 CPU、内存、FPS、卡顿和泄漏检测结果的操作入口。
final class HomeViewController: UIViewController {

    /// 每次点击“增加测试内存”后持有一块 20 MB 数据，便于观察悬浮球内存变化。
    private var retainedMemoryBlocks: [Data] = []

    private let statusLabel: UILabel = {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .footnote)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.textAlignment = .center
        label.text = "测试内存：0 MB"
        return label
    }()

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "BODebugKit 示例"
        view.backgroundColor = .systemBackground
        configureContent()
    }

    /// 使用 ScrollView + StackView 搭建示例入口，兼容小屏设备和动态字体。
    private func configureContent() {
        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)

        let contentStack = UIStackView()
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.axis = .vertical
        contentStack.spacing = 16
        scrollView.addSubview(contentStack)

        let introductionLabel = UILabel()
        introductionLabel.font = .preferredFont(forTextStyle: .body)
        introductionLabel.adjustsFontForContentSizeCategory = true
        introductionLabel.textColor = .label
        introductionLabel.numberOfLines = 0
        introductionLabel.text = """
        右侧悬浮球实时显示 CPU、物理内存和 FPS。点击悬浮球可查看最近约 1 秒的 FPS、卡顿时间和估算掉帧数。

        下面的操作用于主动制造调试数据，方便验证工具是否正常工作。
        """
        contentStack.addArrangedSubview(introductionLabel)

        let leakButton = makeButton(
            title: "打开内存泄漏示例",
            action: #selector(openLeakExample)
        )
        contentStack.addArrangedSubview(leakButton)

        let hitchButton = makeButton(
            title: "制造 350ms 主线程卡顿",
            action: #selector(createMainThreadHitch)
        )
        contentStack.addArrangedSubview(hitchButton)

        let allocateMemoryButton = makeButton(
            title: "增加 20 MB 测试内存",
            action: #selector(allocateTestMemory)
        )
        contentStack.addArrangedSubview(allocateMemoryButton)

        let releaseMemoryButton = makeButton(
            title: "释放全部测试内存",
            action: #selector(releaseTestMemory)
        )
        contentStack.addArrangedSubview(releaseMemoryButton)

        contentStack.addArrangedSubview(statusLabel)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 24),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 24),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -24),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24)
        ])
    }

    /// 创建统一样式的示例按钮。
    private func makeButton(title: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.backgroundColor = .secondarySystemBackground
        button.layer.cornerRadius = 10
        button.contentEdgeInsets = UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    /// 进入现有的泄漏/正常释放对照页面。
    @objc private func openLeakExample() {
        navigationController?.pushViewController(BLeakyViewController(), animated: true)
    }

    /// 故意阻塞主线程，让 CADisplayLink 能够捕获明显的卡顿和掉帧。
    @objc private func createMainThreadHitch() {
        statusLabel.text = "即将制造 350ms 主线程卡顿，请随后点击悬浮球查看性能详情。"

        // 延迟到提示文字完成一次绘制后再阻塞主线程，确保操作反馈可见。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            Thread.sleep(forTimeInterval: 0.35)
            self?.statusLabel.text = "已完成 350ms 主线程卡顿。"
        }
    }

    /// 分配并实际写入 20 MB 数据，确保物理内存页面被提交，便于观察 phys_footprint 变化。
    @objc private func allocateTestMemory() {
        let blockSize = 20 * 1_024 * 1_024
        var block = Data(count: blockSize)

        block.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            // 每个内存页写入一个字节，避免只申请虚拟地址而未产生明显的物理内存变化。
            for index in stride(from: 0, to: bytes.count, by: 4_096) {
                bytes[index] = 1
            }
        }

        retainedMemoryBlocks.append(block)
        updateMemoryStatus()
    }

    /// 释放示例页面主动持有的全部测试数据。
    @objc private func releaseTestMemory() {
        retainedMemoryBlocks.removeAll(keepingCapacity: false)
        updateMemoryStatus()
    }

    private func updateMemoryStatus() {
        let retainedMegabytes = retainedMemoryBlocks.count * 20
        statusLabel.text = "测试内存：\(retainedMegabytes) MB"
    }
}
