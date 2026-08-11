//
//  BODebugBubbleView.swift
//  MyApp2
//

import UIKit

/// 展示当前 App CPU、内存和 FPS 的可拖动悬浮调试球。
///
/// 视图进入 window 后会自动启动性能采样，并以每秒 3 次的频率刷新显示；
/// 离开 window 后自动停止定时器和 FPS 检测。悬浮球始终被限制在父视图安全区内。
/// `@MainActor` 保证定时器回调、UILabel 更新和 CALayer 修改都在主线程执行。
@MainActor
final class BODebugBubbleView: UIView {

    // MARK: - Layout Constants

    /// 悬浮球直径，与参考实现保持一致。
    private let diameter: CGFloat = 61

    /// CPU 环形进度条半径。
    private let progressRadius: CGFloat = 27

    /// UI 每秒刷新 3 次。
    private let refreshInterval: TimeInterval = 1.0 / 3.0

    // MARK: - UI Components

    /// 绘制 CPU 使用率的环形进度层，位于所有文本下方。
    private let progressLayer = CAShapeLayer()

    /// 第一行大号文本，展示 CPU 百分比。
    private let cpuLabel = UILabel()

    /// 第二行文本，展示格式化后的物理内存占用。
    private let memoryLabel = UILabel()

    /// 第三行文本，展示最近一次计算出的 FPS。
    private let fpsLabel = UILabel()

    // MARK: - Monitoring State

    /// 驱动性能数据刷新的定时器；非空表示当前正在监控。
    private var refreshTimer: Timer?

    /// 串行执行 Mach CPU/内存采样，避免线程遍历阻塞主线程或出现任务重叠。
    private let performanceSamplingQueue = DispatchQueue(
        label: "com.bodebugkit.performance-sampling",
        qos: .utility
    )

    /// 标记当前监控会话是否已有采样任务在执行。
    private var isPerformanceSampleInFlight = false

    /// 每次启停监控时递增；用于丢弃上一次会话延迟返回的采样结果。
    private var performanceSamplingGeneration: UInt = 0

    /// 记录是否已经设置过初始位置，防止安全区变化时覆盖用户拖动后的位置。
    private var hasSetInitialPosition = false

    /// 最近一次读取到的 CPU 使用率，单位为百分比。
    /// 多核并行时该值可能超过 100%。
    private(set) var cpuUsage = 0.0

    /// 最近一次读取到的物理内存占用，单位为字节。
    private(set) var memoryUsage: UInt64 = 0

    /// 最近一次由 BOFramePerformanceMonitor 计算得到的 FPS。
    private(set) var fps = 0.0

    // MARK: - Initialization

    /// 通过代码创建悬浮调试球。
    ///
    /// 调用方传入的 origin 会被保留，但尺寸始终固定为 `61 × 61pt`。
    /// 进入 window 后会再根据父视图安全区设置最终初始位置。
    override init(frame: CGRect) {
        // 统一使用固定尺寸，避免外部传入的宽高破坏内部三行文本和圆环布局。
        super.init(
            frame: CGRect(
                origin: frame.origin,
                size: CGSize(width: diameter, height: diameter)
            )
        )

        // 将外观、子视图和交互拆开配置，使初始化流程清晰且便于后续调整。
        configureAppearance()
        configureProgressLayer()
        configureLabels()
        configurePanGesture()
        configureTapGesture()
    }

    /// 当前组件只支持纯代码创建，不支持 Storyboard/XIB 解码。
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - UIView Lifecycle

    /// 当自身 bounds 发生变化时，由 UIKit 重新计算依赖尺寸的圆形路径。
    override func layoutSubviews() {
        super.layoutSubviews()

        // 尺寸发生变化时同步圆角、阴影和进度环几何信息。
        layer.cornerRadius = bounds.width * 0.5
        layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
        progressLayer.frame = bounds
        updateCPUProgressPath()
    }

    /// 视图进入或离开 UIWindow 时由 UIKit 自动调用。
    ///
    /// 将监控生命周期和可见性绑定，避免悬浮球不可见后 Timer 与 CADisplayLink
    /// 仍在后台持续消耗 CPU。
    override func didMoveToWindow() {
        super.didMoveToWindow()

        if window == nil {
            // window 为空表示已经离开可见视图层级，应立即停止采样。
            stopMonitoring()
        } else {
            // 先确定安全位置，再开始刷新性能数据。
            updatePositionForSafeArea()
            startMonitoring()
        }
    }

    /// 状态栏、刘海区域、横竖屏等导致安全区变化时，重新校正悬浮球位置。
    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        updatePositionForSafeArea()
    }

    // MARK: - UI Configuration

    /// 配置白色圆形背景和悬浮阴影。
    private func configureAppearance() {
        // 视图自身提供白色圆形底板。
        backgroundColor = .white

        // 阴影绘制在 bounds 外部，因此不能裁剪 layer 内容。
        layer.masksToBounds = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.1
        layer.shadowOffset = .zero
        layer.shadowRadius = 4
    }

    /// 配置代表 CPU 使用率的强调色圆环。
    private func configureProgressLayer() {
        // 2pt 线宽搭配圆角端点，形成轻量的环形进度效果。
        progressLayer.lineWidth = 2
        progressLayer.lineCap = .round
        progressLayer.lineJoin = .round

        // 使用项目统一的调试强调色。
        progressLayer.strokeColor = BOAppColors.debugAccent.cgColor

        // 只绘制圆弧描边，不填充圆形内部区域。
        progressLayer.fillColor = UIColor.clear.cgColor

        // 添加到主 layer，使后续添加的 UILabel 显示在进度环上方。
        layer.addSublayer(progressLayer)
    }

    /// 按照 CPU、内存、FPS 从上到下配置三行文本。
    private func configureLabels() {
        let accentColor = BOAppColors.debugAccent

        // CPU 是核心指标，使用最大字号并占据悬浮球上半部分。
        cpuLabel.frame = CGRect(x: 0, y: 11, width: diameter, height: 22)
        cpuLabel.font = .systemFont(ofSize: 18)
        cpuLabel.textColor = accentColor
        cpuLabel.textAlignment = .center

        // 多核 CPU 数值可能超过 100%，空间不足时自动缩小字体，避免被裁剪。
        cpuLabel.adjustsFontSizeToFitWidth = true
        cpuLabel.minimumScaleFactor = 0.7
        cpuLabel.text = "--%"
        addSubview(cpuLabel)

        // 内存位于中间行，左右各保留 2pt，降低文字贴边感。
        memoryLabel.frame = CGRect(x: 2, y: 33, width: diameter - 4, height: 12)
        memoryLabel.font = .systemFont(ofSize: 10)
        memoryLabel.textColor = UIColor(white: 0.7, alpha: 1)
        memoryLabel.textAlignment = .center
        memoryLabel.adjustsFontSizeToFitWidth = true
        memoryLabel.minimumScaleFactor = 0.7
        memoryLabel.text = "--"
        addSubview(memoryLabel)

        // FPS 位于最下方，字号最小；首次得到有效采样结果前显示占位符。
        fpsLabel.frame = CGRect(x: 2, y: 45, width: diameter - 4, height: 12)
        fpsLabel.font = .systemFont(ofSize: 8)
        fpsLabel.textColor = .gray
        fpsLabel.textAlignment = .center
        fpsLabel.adjustsFontSizeToFitWidth = true
        fpsLabel.minimumScaleFactor = 0.7
        fpsLabel.text = "-- FPS"
        addSubview(fpsLabel)
    }

    /// 添加单指拖动手势；拖动处理和安全区限制由组件内部完成。
    private func configurePanGesture() {
        let panGestureRecognizer = UIPanGestureRecognizer(
            target: self,
            action: #selector(handlePanGesture(_:))
        )
        panGestureRecognizer.maximumNumberOfTouches = 1
        addGestureRecognizer(panGestureRecognizer)
    }

    /// 添加点击手势，并把悬浮球作为一个可访问的按钮暴露给 VoiceOver。
    private func configureTapGesture() {
        let tapGestureRecognizer = UITapGestureRecognizer(
            target: self,
            action: #selector(handleTapGesture(_:))
        )
        addGestureRecognizer(tapGestureRecognizer)

        isAccessibilityElement = true
        accessibilityLabel = "测试球"
        accessibilityHint = "打开调试选项"
        accessibilityTraits.insert(.button)
    }

    /// 自定义点击行为。
    ///
    /// 设置后，点击悬浮球将调用该闭包，参数为**业务窗口**当前最顶层的控制器，
    /// 调用方可据此自行决定 `push` 或 `present` 到目标页面。
    /// 未设置时走默认逻辑：以模态方式弹出内置调试菜单。
    var onTap: ((UIViewController) -> Void)?

    /// 点击时提供缩放和轻触觉反馈，然后执行自定义行为或默认的调试菜单展示。
    @objc private func handleTapGesture(_ gestureRecognizer: UITapGestureRecognizer) {
        guard gestureRecognizer.state == .ended else { return }

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        playTapFeedbackAnimation()

        // Scene App 使用悬浮球所属 Scene 查找；旧 AppDelegate App 没有 windowScene，
        // 回退到 AppDelegate 主窗口。
        let topViewController: UIViewController?
        if let windowScene = window?.windowScene {
            topViewController = BODebugViewControllerResolver.topBusinessViewController(
                in: windowScene
            )
        } else {
            topViewController = BODebugViewControllerResolver
                .topBusinessViewControllerInForeground()
        }

        guard let topViewController else { return }

        if let onTap {
            // 调用方自定义行为：由其决定 push 或 present。
            onTap(topViewController)
        } else {
            // 默认行为：弹出内置调试菜单，避免重复叠加。
            presentDefaultDebugMenu(from: topViewController)
        }
    }

    /// 悬浮球点击时的缩放弹簧反馈动画。
    private func playTapFeedbackAnimation() {
        // 先缩小再通过弹簧动画恢复，形成明确但不过度的点击反馈。
        transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        UIView.animate(
            withDuration: 0.25,
            delay: 0,
            usingSpringWithDamping: 0.55,
            initialSpringVelocity: 0.5,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
            self.transform = .identity
        }
    }

    /// 默认点击行为：以模态方式弹出内置调试菜单。
    private func presentDefaultDebugMenu(from presenter: UIViewController) {
        // 业务 Alert 或页面转场期间不继续叠加调试菜单，避免 UIKit 报出 present 冲突警告。
        // 用户关闭当前业务弹窗或等待转场结束后，可以再次点击悬浮球进入调试页面。
        guard Self.canPresentDefaultDebugMenu(from: presenter) else { return }

        let menuViewController = BODebugMenuViewController()
        let navigationController = UINavigationController(
            rootViewController: menuViewController
        )
        navigationController.modalPresentationStyle = .fullScreen
        presenter.present(navigationController, animated: true)
    }

    /// 判断业务控制器当前是否适合承载全屏调试菜单。
    ///
    /// 方法保持为 internal，便于通过 XCTest 验证业务 Alert 等关键冲突场景。
    static func canPresentDefaultDebugMenu(from presenter: UIViewController) -> Bool {
        // 不能从 UIAlertController 上继续 present；否则会覆盖业务提示并产生不稳定转场。
        guard !(presenter is UIAlertController) else { return false }

        // 只有已经进入可见窗口、没有处于进出场动画中的控制器才具备展示条件。
        guard presenter.isViewLoaded,
              presenter.view.window != nil,
              !presenter.isBeingPresented,
              !presenter.isBeingDismissed else {
            return false
        }

        // 当前控制器已经展示其他页面时不叠加；调用方可在现有页面关闭后再次点击。
        return presenter.presentedViewController == nil
    }

    // MARK: - Performance Monitoring

    /// 启动 FPS 检测和每秒 3 次的 CPU、内存、FPS UI 刷新。
    private func startMonitoring() {
        // refreshTimer 非空说明已经启动，防止重复进入 window 时创建多个 Timer。
        guard refreshTimer == nil else { return }

        performanceSamplingGeneration &+= 1
        isPerformanceSampleInFlight = false

        // 帧性能由共享的增强监控器持续计算；当前视图只负责读取和展示。
        // 该监控器内部会在进入后台时暂停 CADisplayLink 并重置采样窗口。
        BOFramePerformanceMonitor.shared.start()

        // Timer 首次触发需要等待 1/3 秒，因此先主动刷新一次，避免短暂显示空数据。
        refreshMetrics()

        let timer = Timer(
            timeInterval: refreshInterval,
            target: self,
            selector: #selector(refreshTimerFired(_:)),
            userInfo: nil,
            repeats: true
        )

        // 允许系统在 10% 范围内合并定时器唤醒，在不影响 3Hz 展示的前提下降低开销。
        timer.tolerance = refreshInterval * 0.1

        // 使用 common mode，用户拖动悬浮球或页面滚动时 Timer 仍能继续刷新。
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    /// 停止刷新并释放相关资源。
    private func stopMonitoring() {
        // 该视图没有成功启动过监控时无需减少共享 FPS 监控器的使用计数。
        guard refreshTimer != nil else { return }

        // invalidate 会将 Timer 从 RunLoop 移除，并断开 Timer 对 target 的强引用。
        refreshTimer?.invalidate()
        refreshTimer = nil

        // 使正在后台执行的旧采样结果失效；Mach API 本身执行完毕后会自行释放资源。
        performanceSamplingGeneration &+= 1
        isPerformanceSampleInFlight = false

        // CADisplayLink 同样需要停止，避免页面不可见时继续收到逐帧回调。
        BOFramePerformanceMonitor.shared.stop()
    }

    /// Timer 位于主 RunLoop，通过 selector 调用可以明确保证 UI 更新发生在主线程。
    @objc private func refreshTimerFired(_ timer: Timer) {
        refreshMetrics()
    }

    /// 更新 FPS，并异步采样 CPU 与内存。
    private func refreshMetrics() {
        // 增强监控器约每秒生成一次指标，当前 UI 以 3Hz 读取其最近的 FPS 结果。
        setFPS(BOFramePerformanceMonitor.shared.latestMetrics?.fps ?? 0)

        // 上一次 Mach 采样尚未完成时跳过本轮，避免任务在串行队列中持续堆积。
        guard !isPerformanceSampleInFlight else { return }

        isPerformanceSampleInFlight = true
        let samplingGeneration = performanceSamplingGeneration

        performanceSamplingQueue.async {
            let snapshot = BOAppPerformanceSampler.sample()

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }

                // 视图停止并重新启动监控后，不使用上一会话返回的过期数据。
                guard samplingGeneration == self.performanceSamplingGeneration else { return }

                self.isPerformanceSampleInFlight = false

                // API 失败时保持上一次有效值，避免用 0 伪装成正常采样结果。
                if let currentCPUUsage = snapshot.cpuUsage {
                    self.setCPUUsage(currentCPUUsage)
                }

                if let currentMemoryUsage = snapshot.memoryFootprint {
                    self.setMemoryUsage(currentMemoryUsage)
                }
            }
        }
    }

    /// 更新 CPU 文本和环形进度。
    /// - Parameter usage: 当前进程所有非空闲线程的 CPU 使用率总和，单位为百分比。
    private func setCPUUsage(_ usage: Double) {
        // 防御异常负数；上限不截断，因为多核总 CPU 使用率允许超过 100%。
        cpuUsage = max(usage, 0)
        cpuLabel.text = String(format: "%.0f%%", cpuUsage)
        updateCPUProgressPath()
    }

    /// CPU 文本保留多核总使用率；圆环只在 0...100% 范围内绘制一圈。
    private func updateCPUProgressPath() {
        // 将百分比压缩到 0...1；超过 100% 时圆环保持完整一圈。
        let progress = min(max(cpuUsage, 0), 100) / 100

        // 从圆形正上方开始，顺时针绘制与 CPU 比例对应的弧线。
        let startAngle = -CGFloat.pi * 0.5
        let endAngle = startAngle + CGFloat(progress) * 2 * .pi
        let path = UIBezierPath(
            arcCenter: CGPoint(x: bounds.midX, y: bounds.midY),
            radius: progressRadius,
            startAngle: startAngle,
            endAngle: endAngle,
            clockwise: true
        )

        // 高频刷新时关闭 CAShapeLayer 的隐式动画，避免进度环滞后于实时数值。
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        progressLayer.path = path.cgPath
        CATransaction.commit()
    }

    /// 更新内存字节数，并按照 KB、MB、GB 自动格式化。
    /// - Parameter usage: `phys_footprint` 返回的字节数。
    private func setMemoryUsage(_ usage: UInt64) {
        memoryUsage = usage
        memoryLabel.text = formattedMemoryUsage(usage)
    }

    /// 更新 FPS 文本。检测器尚未完成首个采样窗口时显示占位符。
    /// - Parameter value: 最近一个 FPS 采样窗口的平均帧率。
    private func setFPS(_ value: Double) {
        fps = max(value, 0)
        fpsLabel.text = fps > 0 ? String(format: "%.1f FPS", fps) : "-- FPS"
    }

    /// 将字节数转换成适合在悬浮球中显示的二进制容量单位。
    /// - Parameter bytes: 内存占用字节数。
    /// - Returns: 保留一位小数的 KB、MB 或 GB 文本。
    private func formattedMemoryUsage(_ bytes: UInt64) -> String {
        // 转为 Double 后进行带小数的单位换算；每一级按照 1024 进位。
        let value = Double(bytes)
        let kilobyte = 1_024.0
        let megabyte = kilobyte * 1_024
        let gigabyte = megabyte * 1_024

        // 小于 1MB 使用 KB，小于 1GB 使用 MB，其余使用 GB。
        if value < megabyte {
            return String(format: "%.1f KB", value / kilobyte)
        } else if value < gigabyte {
            return String(format: "%.1f MB", value / megabyte)
        } else {
            return String(format: "%.1f GB", value / gigabyte)
        }
    }

    // MARK: - Dragging

    /// 拖动过程中实时限制圆心，保证整个悬浮球始终处于安全区内。
    @objc private func handlePanGesture(_ gestureRecognizer: UIPanGestureRecognizer) {
        // 位移和 center 都使用父视图坐标系；没有父视图时无法计算新位置。
        guard let superview else { return }

        // translation 是自上次清零以来，手指在父视图坐标系中的增量位移。
        let translation = gestureRecognizer.translation(in: superview)

        // 将增量叠加到当前 center，得到用户本次期望移动到的位置。
        let proposedCenter = CGPoint(
            x: center.x + translation.x,
            y: center.y + translation.y
        )

        // 修正目标圆心，避免悬浮球任何一部分越出父视图安全区。
        center = constrainedCenter(
            proposedCenter,
            in: superview.safeAreaLayoutGuide.layoutFrame
        )

        // 已经消费本次增量，将 translation 清零，下一次只处理新增位移。
        gestureRecognizer.setTranslation(.zero, in: superview)
    }

    /// 首次显示时放置在安全区右侧中央，之后仅修正越界位置。
    private func updatePositionForSafeArea() {
        guard let superview else { return }

        // 先完成父视图布局，确保 safeAreaLayoutGuide.layoutFrame 是最新结果。
        superview.layoutIfNeeded()
        let safeAreaFrame = superview.safeAreaLayoutGuide.layoutFrame

        // 布局早期安全区可能为空，等待后续 didMoveToWindow 或安全区回调再次处理。
        guard !safeAreaFrame.isEmpty else { return }

        if hasSetInitialPosition {
            // 横竖屏切换等场景只修正越界，不重置用户之前选择的位置。
            center = constrainedCenter(center, in: safeAreaFrame)
        } else {
            // 传入右边缘和垂直中点；边界算法会向左减去半径，使右边缘恰好贴边。
            center = constrainedCenter(
                CGPoint(x: safeAreaFrame.maxX, y: safeAreaFrame.midY),
                in: safeAreaFrame
            )
            hasSetInitialPosition = true
        }
    }

    /// 将目标圆心限制到可完整容纳悬浮球的安全范围内。
    private func constrainedCenter(
        _ proposedCenter: CGPoint,
        in safeAreaFrame: CGRect
    ) -> CGPoint {
        // 圆心本身不能直接到达安全区边缘，否则会有半个悬浮球越界。
        let horizontalRadius = bounds.width * 0.5
        let verticalRadius = bounds.height * 0.5

        // 将安全区四边分别向内缩进水平/垂直半径，得到圆心的合法范围。
        let minimumX = safeAreaFrame.minX + horizontalRadius
        let maximumX = safeAreaFrame.maxX - horizontalRadius
        let minimumY = safeAreaFrame.minY + verticalRadius
        let maximumY = safeAreaFrame.maxY - verticalRadius

        // 正常情况下使用 min/max 夹紧 X；如果安全区比悬浮球还窄，则退化到水平居中。
        let constrainedX = minimumX <= maximumX
            ? min(max(proposedCenter.x, minimumX), maximumX)
            : safeAreaFrame.midX

        // 正常情况下使用 min/max 夹紧 Y；如果安全区比悬浮球还矮，则退化到垂直居中。
        let constrainedY = minimumY <= maximumY
            ? min(max(proposedCenter.y, minimumY), maximumY)
            : safeAreaFrame.midY

        // 将修正后的坐标返回给拖动处理或安全区更新逻辑。
        return CGPoint(x: constrainedX, y: constrainedY)
    }
}
