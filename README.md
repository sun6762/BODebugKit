# BODebugKit

面向 iOS（UIKit）的轻量调试工具库，包含实时性能悬浮球与内存泄漏检测。

- 最低支持 **iOS 13**，使用 Swift 5 语言模式与 Objective-C 混编。
- 最低构建工具为 **Xcode 13.2**；项目使用 Swift Concurrency 的 `@MainActor` / `Task`，
  Xcode 13.2 起可将相关运行时稳定回部署到 iOS 13 和 iOS 14。
- 通过 **CocoaPods** 集成。
- 调试源码统一放在 `BODebugKit/Debug` subspec 中；按下方方式集成后，Release App 不会链接该模块，最终产物不包含调试工具代码。

## 功能

- **性能悬浮球**：全局浮动的可拖动小球，实时显示 App 的 CPU、物理内存和 FPS。
- **内存泄漏检测**：集成 [MLeaksFinder](https://github.com/Tencent/MLeaksFinder)，
  自动发现 UIViewController / UIView 的释放泄漏，并以弹窗和日志展示详细信息。

## 安装

在 `Podfile` 中仅为 Debug 构建配置添加调试 subspec：

```ruby
pod 'BODebugKit/Debug',
    :git => 'https://github.com/sun6762/BODebugKit.git',
    :configurations => ['Debug']
```

然后执行 `pod install`。`Release` 不在 `:configurations` 列表中，因此 App 的 Release 配置不会链接
`BODebugKit`。如果项目使用 `Development`、`Staging` 等自定义调试配置，需要把对应名称显式加入数组；
不要把正式发布配置加入该数组。

> `BODebugKit.podspec` 中的 `swift_version = '5.0'` 表示 Swift 5 **语言模式**，不代表可以使用
> Xcode 11/12 编译。由于源码使用 `@MainActor` 和 `Task`，集成工程需要使用 Xcode 13.2 或更高版本。

## 快速开始

在 `SceneDelegate` 场景连接回调中启用。使用 `canImport(BODebugKit)` 与 Podfile 的配置隔离保持一致：

```swift
#if canImport(BODebugKit)
import BODebugKit
#endif

func scene(_ scene: UIScene,
           willConnectTo session: UISceneSession,
           options connectionOptions: UIScene.ConnectionOptions) {
    guard let windowScene = (scene as? UIWindowScene) else { return }
    // ... 你的业务窗口搭建 ...

    #if canImport(BODebugKit)
    // 显示性能悬浮球，并自动监听、弹出内存泄漏提示。
    BODebugBubble.shared.show(in: windowScene)
    #endif
}
```

仅使用 `AppDelegate`、没有 `SceneDelegate` 时，可在业务窗口创建并显示后调用
`BODebugBubble.shared.show()`；它会优先选取前台活跃的窗口场景，找不到 Scene 时自动回退到
`AppDelegate.window`：

```swift
#if canImport(BODebugKit)
import BODebugKit
#endif

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UINavigationController(rootViewController: HomeViewController())
        window.makeKeyAndVisible()
        self.window = window

        #if canImport(BODebugKit)
        BODebugBubble.shared.show()
        #endif

        return true
    }
}
```

## 性能悬浮球

### 接口

| 接口 | 说明 |
|------|------|
| `BODebugBubble.shared.show(in:)` | 在指定 `UIWindowScene` 中显示悬浮球 |
| `BODebugBubble.shared.show()` | 自动选取前台活跃场景；旧 AppDelegate 生命周期下回退到主窗口显示 |
| `BODebugBubble.shared.hide(in:)` | 只隐藏并释放指定 Scene 的悬浮球 |
| `BODebugBubble.shared.hide()` | 隐藏并释放所有 Scene 的悬浮球与采样资源 |
| `BODebugBubble.shared.isVisible` | 查询是否有任意 Scene 正在显示悬浮球 |
| `BODebugBubble.shared.onTap` | 自定义点击行为 |

每个 `UIWindowScene` 都有独立的悬浮球窗口。点击行为只在悬浮球所属 Scene 内查找业务控制器，
支持 presented controller、Navigation、TabBar、SplitView 和自定义子控制器；找不到前台活跃 Scene
时 `show()` 不会回退到后台场景。

### 显示的指标

悬浮球分三行展示，UI 每秒刷新 3 次：CPU 使用率（多核可超 100%，外圈为环形进度）、
物理内存占用（`phys_footprint`，自动换算单位）、实时 FPS（兼容 60/120Hz 及动态刷新率）。
CPU 的线程遍历和内存 Mach API 查询在专用串行后台队列执行，采样完成后只在主线程更新 UI，
避免调试工具自身阻塞主线程并污染 FPS、卡顿统计结果。

### 性能详情页面

点击悬浮球进入“测试球”页面后，“实时性能”区域会展示：

- 实时 FPS；
- 最近约 1 秒内的累计卡顿时间，单位为毫秒；
- 最近约 1 秒内的估算掉帧数。

页面每秒刷新 3 次显示内容，底层帧性能监控器每约 1 秒生成一个采样结果。卡顿时间和掉帧数
由 `CADisplayLink` 的实际帧间隔与预期刷新间隔计算得到，属于辅助定位页面流畅度问题的估算数据，
不等同于系统级性能分析结果；需要精确分析时应配合 Instruments 使用。

### 自定义点击行为

默认点击悬浮球弹出内置调试菜单。设置 `onTap` 可改为跳转到自定义页面，闭包参数为业务窗口
当前最顶层的控制器：

```swift
BODebugBubble.shared.onTap = { topViewController in
    topViewController.navigationController?.pushViewController(MyPage(), animated: true)
    // 或：topViewController.present(MyPage(), animated: true)
}
```

未设置时走默认逻辑。可在 `show` 之前或之后设置。

## 内存泄漏检测

检测由 MLeaksFinder 各 UIKit 分类的 `+load` 在 Debug 构建下自动开启。
显示悬浮球时会自动监听检测结果；发现疑似泄漏后将弹出提示，并通过 `debugPrint`
输出泄漏对象信息及本地泄漏日志文件的完整沙盒路径。

- 调试 Pod 仅由配置的 Debug App 链接；Release 最终产物不包含该模块及其检测代码。
- 检测能定位「哪个对象泄漏」，但不含具体引用循环链，可配合 Xcode Memory Graph Debugger 定位。
- 若某对象确实不应释放，可在其类中重写 `-willDealloc` 返回 `NO` 以忽略。
- 如只需接收结果、不用内置弹窗，可自行监听通知 `Notification.Name("MLFindedMemoryLeaksNotification")`。

## 许可证

- 本库原创代码采用 **MIT** 许可证，见 [`LICENSE`](LICENSE)。
- 包含第三方组件 MLeaksFinder（BSD 3-Clause），声明见
  [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。分发时请一并保留相关声明。
