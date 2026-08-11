//
//  BOLeakAlertPresenter.swift
//  BODebugKit
//

import UIKit

/// 将 MLeaksFinder 的泄漏检测结果以弹窗形式展示，便于人工验证检测是否生效。
///
/// MLeaksFinder 在判定疑似泄漏时，除了打印控制台日志，还会发出名为
/// `MLFindedMemoryLeaksNotification` 的通知，其 `object` 为 View-ViewController 栈数组。
/// 该类监听此通知，并负责事件去重、排队以及串行展示，避免短时间内发现多个泄漏时
/// 叠加多个 `UIAlertController`，或者因为 App 暂时不在前台而丢失提示。
@MainActor
public final class BOLeakAlertPresenter {

    /// 全局共享实例。显示调试悬浮球时会自动开始监听，也可以单独调用 `startObserving()`。
    public static let shared = BOLeakAlertPresenter()

    /// MLeaksFinder 发出的疑似泄漏通知名，与 Objective-C 侧字符串保持一致。
    private static let leakNotificationName = Notification.Name("MLFindedMemoryLeaksNotification")

    /// Objective-C 泄漏通知中携带本地日志文件路径时使用的 userInfo Key。
    private static let logFilePathUserInfoKey = "MLMemoryLeakLogFilePath"

    /// Objective-C 泄漏通知中携带泄漏对象指针时使用的 userInfo Key。
    ///
    /// 对象指针只用于当前进程内区分泄漏事件，不会被解引用，也不会跨启动持久化。
    private static let leakedObjectPointerUserInfoKey = "MLMemoryLeakObjectPointer"

    /// 展示条件暂时不满足时的重试间隔。
    ///
    /// 例如业务页面正在执行 present/dismiss 转场，稍后重试可以避免 UIKit 拒绝展示弹窗。
    private static let presentationRetryDelay: TimeInterval = 0.5

    /// 泄漏通知观察者。它是否存在也用于保证 `startObserving()` 幂等。
    private var leakObserver: NSObjectProtocol?

    /// App/Scene 生命周期观察者，用于返回前台后继续消费尚未展示的事件。
    private var foregroundObservers: [NSObjectProtocol] = []

    /// 泄漏事件的有界队列，统一负责去重、20 条上限和先进先出顺序。
    private var eventQueue = BOLeakEventQueue(maximumPendingEventCount: 20)

    /// 当前是否正在展示泄漏弹窗，确保任意时刻最多只有一个泄漏弹窗。
    private var isPresentingLeakAlert = false

    /// 已从队列取出、正在尝试展示或已经展示的事件。
    ///
    /// 如果 UIKit 因转场状态拒绝展示，可以将它重新插回队首，避免事件丢失。
    private var presentingEvent: BOLeakEvent?

    /// 当前泄漏弹窗使用弱引用保存，避免展示器额外延长控制器生命周期。
    private weak var presentedLeakAlert: UIAlertController?

    /// 延迟展示任务。同一时刻只允许存在一个重试任务，避免重复调度。
    private var presentationRetryWorkItem: DispatchWorkItem?

    private init() {}

    /// 开始监听泄漏通知。重复调用不会重复注册。
    public func startObserving() {
        guard leakObserver == nil else { return }

        leakObserver = NotificationCenter.default.addObserver(
            forName: Self.leakNotificationName,
            object: nil,
            queue: .main
        ) { notification in
            // 虽然观察者指定了主队列，但闭包并不具备 MainActor 类型信息，因此显式进入 MainActor。
            Task { @MainActor in
                BOLeakAlertPresenter.shared.receiveLeakNotification(notification)
            }
        }

        // App 或某个 Scene 重新激活时，业务窗口才可能重新具备展示弹窗的条件。
        let foregroundNotificationNames: [Notification.Name] = [
            UIApplication.didBecomeActiveNotification,
            UIScene.didActivateNotification
        ]

        foregroundObservers = foregroundNotificationNames.map { name in
            NotificationCenter.default.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { _ in
                Task { @MainActor in
                    BOLeakAlertPresenter.shared.resumePendingPresentation()
                }
            }
        }
    }

    /// 停止监听并清理未展示的事件与重试任务。
    ///
    /// 已经显示在页面上的系统弹窗不会被强制移除，避免调用该方法时打断用户操作；
    /// 但弹窗关闭后不会再继续展示旧队列中的内容。
    public func stopObserving() {
        if let leakObserver = leakObserver {
            NotificationCenter.default.removeObserver(leakObserver)
            self.leakObserver = nil
        }

        foregroundObservers.forEach(NotificationCenter.default.removeObserver)
        foregroundObservers.removeAll()

        presentationRetryWorkItem?.cancel()
        presentationRetryWorkItem = nil
        eventQueue.removeAll()
        presentingEvent = nil
        isPresentingLeakAlert = false
    }

    /// 解析一次 Objective-C 通知，并保证控制台日志不受弹窗去重和排队逻辑影响。
    private func receiveLeakNotification(_ notification: Notification) {
        let viewStack = notification.object
        let detail = Self.makeLeakDetail(from: viewStack)
        let logFilePath = notification.userInfo?[Self.logFilePathUserInfoKey] as? String
        let objectPointer = notification.userInfo?[Self.leakedObjectPointerUserInfoKey] as? NSNumber

        // 每一次原始检测事件都输出日志。即使弹窗因重复事件被过滤，控制台仍保留完整检测记录。
        Self.debugPrintLeak(detail: detail, logFilePath: logFilePath)

        let event = BOLeakEvent(
            identifier: Self.makeEventIdentifier(
                objectPointer: objectPointer,
                viewStack: viewStack
            ),
            detail: detail,
            logFilePath: logFilePath
        )
        enqueue(event)
    }

    /// 将事件放入待展示队列，并按照事件签名过滤重复通知。
    private func enqueue(_ event: BOLeakEvent) {
        guard eventQueue.enqueue(event) else { return }
        presentNextEventIfPossible()
    }

    /// App 或 Scene 返回前台后恢复弹窗状态，并尝试消费下一条事件。
    private func resumePendingPresentation() {
        recoverInterruptedPresentationIfNeeded()
        presentNextEventIfPossible()
    }

    /// 在当前 UI 状态允许时展示队首事件。
    private func presentNextEventIfPossible() {
        guard leakObserver != nil, !eventQueue.isEmpty else { return }

        recoverInterruptedPresentationIfNeeded()
        guard !isPresentingLeakAlert else { return }

        // App 非活跃时不触发 UI 展示，事件继续留在队列中，等待前台通知恢复。
        guard UIApplication.shared.applicationState == .active else { return }

        guard let topController = Self.topMostViewController(),
              isReadyForPresentation(topController) else {
            schedulePresentationRetry()
            return
        }

        guard let event = eventQueue.dequeue() else { return }
        presentingEvent = event
        isPresentingLeakAlert = true

        let alert = makeLeakAlert(for: event)
        presentedLeakAlert = alert
        topController.present(alert, animated: true)

        // UIKit 的 present 没有错误回调。延迟检查 presentingViewController，若展示失败则把事件放回队首。
        schedulePresentationVerification(for: alert)
    }

    /// 判断当前最顶层控制器是否适合立即承载一个新的弹窗。
    private func isReadyForPresentation(_ viewController: UIViewController) -> Bool {
        // 不在另一个 UIAlertController 上叠加泄漏弹窗，等待现有弹窗关闭后重试。
        guard !(viewController is UIAlertController) else { return false }

        // 控制器必须已经进入可见窗口，且当前没有执行展示或消失转场。
        guard viewController.isViewLoaded,
              viewController.view.window != nil,
              !viewController.isBeingPresented,
              !viewController.isBeingDismissed else {
            return false
        }

        return viewController.presentedViewController == nil
    }

    /// 创建单个泄漏弹窗。两个按钮都会结束当前事件并继续处理队列。
    private func makeLeakAlert(for event: BOLeakEvent) -> UIAlertController {
        let alert = UIAlertController(
            title: "检测到疑似内存泄漏",
            message: event.detail,
            preferredStyle: .alert
        )

        // 复制完整信息，便于粘贴到问题单或聊天中；如果存在日志路径，也一并复制。
        alert.addAction(UIAlertAction(title: "复制详情", style: .default) { [weak self] _ in
            var copiedText = event.detail
            if let logFilePath = event.logFilePath {
                copiedText += "\n本地泄漏日志：\(logFilePath)"
            }
            UIPasteboard.general.string = copiedText
            self?.finishPresentingCurrentEvent()
        })

        alert.addAction(UIAlertAction(title: "知道了", style: .cancel) { [weak self] _ in
            self?.finishPresentingCurrentEvent()
        })
        return alert
    }

    /// 当前弹窗操作完成后重置展示状态，并在系统关闭动画结束后展示下一条。
    private func finishPresentingCurrentEvent() {
        presentationRetryWorkItem?.cancel()
        presentationRetryWorkItem = nil
        presentingEvent = nil
        presentedLeakAlert = nil
        isPresentingLeakAlert = false

        // UIAlertAction 回调触发时 dismiss 动画尚未结束，稍后再执行下一次 present。
        schedulePresentationRetry(delay: Self.presentationRetryDelay)
    }

    /// 修复弹窗被业务代码主动关闭、Scene 断开等情况下遗留的“正在展示”状态。
    private func recoverInterruptedPresentationIfNeeded() {
        guard isPresentingLeakAlert else { return }

        let alertIsStillPresented = presentedLeakAlert?.presentingViewController != nil
        guard !alertIsStillPresented else { return }

        if let presentingEvent = presentingEvent {
            eventQueue.prependForRetry(presentingEvent)
        }
        self.presentingEvent = nil
        presentedLeakAlert = nil
        isPresentingLeakAlert = false
    }

    /// 安排一次延迟重试；已有未执行任务时不重复安排。
    private func schedulePresentationRetry(
        delay: TimeInterval? = nil
    ) {
        guard leakObserver != nil,
              !eventQueue.isEmpty,
              presentationRetryWorkItem == nil else {
            return
        }

        let resolvedDelay = delay ?? Self.presentationRetryDelay
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.presentationRetryWorkItem = nil
            self.presentNextEventIfPossible()
        }
        presentationRetryWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + resolvedDelay, execute: workItem)
    }

    /// 验证 UIKit 是否真正建立了展示关系；展示失败时恢复事件并重试。
    private func schedulePresentationVerification(for alert: UIAlertController) {
        let workItem = DispatchWorkItem { [weak self, weak alert] in
            guard let self = self else { return }
            self.presentationRetryWorkItem = nil

            guard self.isPresentingLeakAlert,
                  self.presentedLeakAlert === alert,
                  alert?.presentingViewController == nil else {
                return
            }

            self.recoverInterruptedPresentationIfNeeded()
            self.schedulePresentationRetry()
        }
        presentationRetryWorkItem = workItem
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Self.presentationRetryDelay,
            execute: workItem
        )
    }

    /// 生成当前运行周期内的事件去重签名。
    private static func makeEventIdentifier(
        objectPointer: NSNumber?,
        viewStack: Any?
    ) -> String {
        if let objectPointer = objectPointer {
            return "pointer:\(objectPointer.uint64Value)"
        }

        // 兼容没有传递对象指针的旧版 Objective-C 通知，退化为层级路径签名。
        let path = normalizedLevels(from: viewStack).joined(separator: " -> ")
        return path.isEmpty ? "unknown-leak" : "path:\(path)"
    }

    /// 将泄漏详情与本地日志路径统一输出到调试控制台。
    private static func debugPrintLeak(detail: String, logFilePath: String?) {
        let resolvedPath = logFilePath ?? "日志文件创建失败"
        debugPrint("⚠️ [MemoryLeak]\n\(detail)\n本地泄漏日志：\(resolvedPath)")
    }

    /// 将通知携带的 View-ViewController 栈整理成详细、可读的泄漏描述。
    /// - Parameter viewStack: 通知的 `object`，正常情况下是 `[String]` 层级路径。
    /// - Returns: 多行文本，包含泄漏对象、层级路径、检测时间和排查建议。
    private static func makeLeakDetail(from viewStack: Any?) -> String {
        let levels = normalizedLevels(from: viewStack)

        var lines: [String] = []

        // 1. 泄漏对象：取路径最深一层，通常就是未被释放的那个对象。
        if let leaked = levels.last {
            lines.append("泄漏对象：\(leaked)")
        } else {
            lines.append("泄漏对象：未知")
        }

        // 2. 检测时间。
        lines.append("检测时间：\(timestampFormatter.string(from: Date()))")

        // 3. 完整的 View-ViewController 层级路径，逐层编号并缩进。
        if !levels.isEmpty {
            lines.append("")
            lines.append("对象层级路径（从根到泄漏对象）：")
            for (index, level) in levels.enumerated() {
                let indent = String(repeating: "　", count: index) // 全角空格，层级更清晰
                lines.append("\(indent)\(index + 1). \(level)")
            }
        }

        // 4. 排查建议。
        lines.append("")
        lines.append("排查建议：")
        lines.append("• 检查该对象的 block/闭包是否遗漏 [weak self]")
        lines.append("• 检查 delegate 是否使用了 strong 而非 weak")
        lines.append("• 检查 Timer / NotificationCenter / KVO 是否未及时释放")
        lines.append("• 若确认不是泄漏，可在该类中重写 -willDealloc 返回 NO 以忽略")

        return lines.joined(separator: "\n")
    }

    /// 把通知携带的原始栈信息规整为干净的层级字符串数组。
    ///
    /// MLeaksFinder 生成的栈元素可能形如 `"view(UIView), "`（带关系前缀和尾随逗号空格），
    /// 这里统一去除首尾空白和尾随逗号，便于展示。
    private static func normalizedLevels(from viewStack: Any?) -> [String] {
        guard let array = viewStack as? [String] else {
            // 非预期格式时，退化为原始描述，避免丢失信息。
            if let viewStack = viewStack {
                return ["\(viewStack)"]
            }
            return []
        }

        return array.map { raw in
            var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.hasSuffix(",") {
                text.removeLast()
            }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// 用于展示检测时间的格式化器，精确到秒。
    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    /// 查找当前前台活跃 Scene 中最适合展示弹窗的业务控制器。
    private static func topMostViewController() -> UIViewController? {
        BODebugViewControllerResolver.topBusinessViewControllerInForeground()
    }
}
