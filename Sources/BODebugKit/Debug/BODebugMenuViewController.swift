//
//  BODebugMenuViewController.swift
//  MyApp2
//

import UIKit

/// 点击悬浮调试球后展示的设置页面。
///
/// 内存泄漏检测在 Debug subspec 被加载时自动开启，不再通过本页面提供开关。
/// 页面通过 TableView 展示最近一个采样窗口的 FPS、卡顿时间和估算掉帧数。
@MainActor
final class BODebugMenuViewController: UIViewController {

    /// 实时性能区域当前展示的指标。
    private enum PerformanceRow: Int, CaseIterable {
        case fps
        case hitchTime
        case droppedFrames

        /// 面向调试用户的指标名称，同时作为 Cell 的无障碍描述前缀。
        var title: String {
            switch self {
            case .fps:
                return "实时 FPS"
            case .hitchTime:
                return "卡顿时间（最近 1 秒）"
            case .droppedFrames:
                return "掉帧数（最近 1 秒）"
            }
        }
    }

    private enum Constants {
        static let performanceCellReuseIdentifier = "BODebugPerformanceCell"

        /// 与悬浮球保持一致，每秒刷新 3 次页面上的性能数值。
        static let refreshInterval: TimeInterval = 1.0 / 3.0
    }

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    /// 定时读取增强帧性能监控器的最新采样结果。
    private var refreshTimer: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()

        configureNavigationItem()
        configureTableView()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        startRefreshingPerformanceMetrics()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopRefreshingPerformanceMetrics()
    }

    deinit {
        refreshTimer?.invalidate()
    }

    /// 配置导航栏标题和显式关闭入口。
    private func configureNavigationItem() {
        navigationItem.title = "测试球"
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: self,
            action: #selector(closeButtonTapped)
        )
    }

    /// TableView 占满页面，并由安全区和系统自动管理导航栏内容偏移。
    private func configureTableView() {
        view.backgroundColor = BOAppColors.background

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = BOAppColors.background
        tableView.dataSource = self
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    /// 启动页面数值刷新。重复调用不会创建多个 Timer。
    private func startRefreshingPerformanceMetrics() {
        guard refreshTimer == nil else { return }

        // 页面刚显示时立即刷新一次，避免等待 Timer 首次触发才显示已有采样结果。
        refreshVisiblePerformanceCells()

        let timer = Timer(
            timeInterval: Constants.refreshInterval,
            target: self,
            selector: #selector(refreshTimerFired(_:)),
            userInfo: nil,
            repeats: true
        )
        timer.tolerance = Constants.refreshInterval * 0.1
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    /// 停止页面数值刷新并解除 Timer 对控制器的强引用。
    private func stopRefreshingPerformanceMetrics() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    @objc private func refreshTimerFired(_ timer: Timer) {
        refreshVisiblePerformanceCells()
    }

    /// 只更新当前可见的性能 Cell，避免每秒多次 reload 整个 TableView。
    private func refreshVisiblePerformanceCells() {
        for cell in tableView.visibleCells {
            guard
                let indexPath = tableView.indexPath(for: cell),
                let row = PerformanceRow(rawValue: indexPath.row)
            else {
                continue
            }

            configure(cell, for: row)
        }
    }

    /// 根据最近一个约 1 秒采样窗口的结果更新 Cell。
    private func configure(_ cell: UITableViewCell, for row: PerformanceRow) {
        let metrics = BOFramePerformanceMonitor.shared.latestMetrics
        let value: String

        switch row {
        case .fps:
            value = metrics.map { String(format: "%.1f", $0.fps) } ?? "--"
        case .hitchTime:
            value = metrics.map {
                String(format: "%.1f ms", $0.hitchTimeMilliseconds)
            } ?? "--"
        case .droppedFrames:
            value = metrics.map { "\($0.droppedFrameCount) 帧" } ?? "--"
        }

        cell.textLabel?.text = row.title
        cell.detailTextLabel?.text = value
        cell.accessibilityLabel = "\(row.title)，\(value)"
    }

    @objc private func closeButtonTapped() {
        dismiss(animated: true)
    }
}

extension BODebugMenuViewController: UITableViewDataSource {

    func numberOfSections(in tableView: UITableView) -> Int {
        1
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        PerformanceRow.allCases.count
    }

    func tableView(
        _ tableView: UITableView,
        cellForRowAt indexPath: IndexPath
    ) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(
            withIdentifier: Constants.performanceCellReuseIdentifier
        ) ?? UITableViewCell(
            style: .value1,
            reuseIdentifier: Constants.performanceCellReuseIdentifier
        )

        guard let row = PerformanceRow(rawValue: indexPath.row) else {
            assertionFailure("Unexpected performance row: \(indexPath.row)")
            return cell
        }

        cell.selectionStyle = .none
        cell.textLabel?.font = .preferredFont(forTextStyle: .body)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.font = .preferredFont(forTextStyle: .body)
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        configure(cell, for: row)
        return cell
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "实时性能"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "数据按最近约 1 秒统计，掉帧数为估算值。"
    }
}
