# BODebugKit 完整示例

该目录包含一个最低支持 iOS 13、完全使用 UIKit 代码搭建的示例 App。工程通过本地 CocoaPods
依赖引入上一级目录中的 `BODebugKit/Debug`，Release App 不会链接调试工具，最终产物不包含相关代码。

## 运行

进入当前目录并安装本地 Pod：

```bash
cd Example
pod install --no-repo-update
open BODebugKitExample.xcworkspace
```

在 Xcode 中选择 `BODebugKitExample` Scheme 和任意 iOS 13 及以上模拟器，然后运行 Debug 配置。
请打开 `.xcworkspace`，不要直接打开 `.xcodeproj`。

如果修改了 `project.yml`，先执行 `xcodegen generate` 重新生成 Xcode 工程，再执行 `pod install`。

## 自动化测试

`BODebugKitExample` Scheme 已包含 `BODebugKitExampleTests` 单元测试 Target。在 Xcode 中打开
`BODebugKitExample.xcworkspace` 后按 `Command-U` 即可运行。当前测试覆盖：

- 稳定 60Hz 与 120Hz 的 FPS 计算；
- 长帧对应的累计卡顿时间和估算掉帧数；
- 前后台切换时重置未完成的帧采样窗口；
- 泄漏事件的先进先出顺序、对象去重、20 条容量策略和失败重试顺序；
- 业务 Alert 或不可见控制器不能继续弹出调试菜单。

## 示例内容

App 启动后会在右侧显示性能悬浮球。悬浮球显示 CPU、物理内存和 FPS；点击悬浮球会全屏打开
“测试球”页面，展示最近约 1 秒的 FPS、累计卡顿时间和估算掉帧数。

首页提供以下验证入口：

- **打开内存泄漏示例**：进入后选择“制造泄漏”并返回，约 2 秒后应出现疑似泄漏弹窗；
  控制台会通过 `debugPrint` 输出泄漏详情和本地日志文件路径。“正常释放”模式用于对照验证。
- **制造 350ms 主线程卡顿**：主动阻塞主线程，随后点击悬浮球查看卡顿时间和掉帧数变化。
- **增加 20 MB 测试内存**：分配并写入真实内存页，用于观察悬浮球的 `phys_footprint` 变化。
- **释放全部测试内存**：释放示例页面主动持有的数据。

## 接入位置

本地 Pod 及 Debug 配置隔离位于 [`Podfile`](Podfile)：

```ruby
pod 'BODebugKit/Debug', :path => '..', :configurations => ['Debug']
```

悬浮球入口位于 `BODebugKitExample/SceneDelegate.swift`：

```swift
#if canImport(BODebugKit)
import BODebugKit
#endif

#if canImport(BODebugKit)
BODebugBubble.shared.show(in: windowScene)
#endif
```

本示例工程使用 Scene 生命周期；如果宿主 App 只有 `AppDelegate`、没有 `SceneDelegate`，请在业务
`window` 创建并 `makeKeyAndVisible()` 后调用无参 `BODebugBubble.shared.show()`。
