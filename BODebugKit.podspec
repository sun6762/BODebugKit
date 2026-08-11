Pod::Spec.new do |s|
  s.name             = 'BODebugKit'
  s.version          = '0.1.1'
  s.summary          = '面向 iOS (UIKit) 的轻量调试工具：性能悬浮球与内存泄漏检测。'

  s.description      = <<-DESC
  BODebugKit 提供两类调试能力：
  1. 性能悬浮球：全局浮动的可拖动小球，实时显示 App 的 CPU、物理内存和 FPS。
  2. 内存泄漏检测：集成 MLeaksFinder，自动发现 UIViewController / UIView 的释放泄漏，
     并以弹窗和日志展示详细信息。
  调试源码统一由 Debug subspec 提供。按照 README 限定到 Debug 构建配置后，
  Release 不会链接 BODebugKit。
  DESC

  s.homepage         = 'https://github.com/sun6762/BODebugKit'
  s.license          = { :type => 'MIT', :file => 'LICENSE' }
  s.author           = { 'sun6762' => 'https://github.com/sun6762' }
  s.source           = { :git => 'https://github.com/sun6762/BODebugKit.git', :tag => s.version.to_s }

  s.ios.deployment_target = '13.0'
  # 这里声明的是 Swift 5 语言模式，不是最低编译器版本。源码使用 @MainActor / Task，
  # 实际构建需要 Xcode 13.2+，以支持 Swift Concurrency 回部署到 iOS 13/14。
  s.swift_version    = '5.0'
  s.requires_arc     = true

  # 所有调试源码只归属于显式的 Debug subspec。调用方还需要在 Podfile 中通过
  # :configurations => ['Debug'] 限定依赖，Release 才不会编译和链接该模块。
  s.subspec 'Debug' do |debug|
    debug.source_files = [
      'Sources/BODebugKit/Debug/**/*.{h,m,swift}',
      'Sources/BODebugKit/MLeaksFinder/**/*.{h,m}',
      'Sources/BODebugKit/UITools/**/*.{h,m,swift}'
    ]

    # MLeaksFinder 是 BODebugKit 的内部实现，不属于对业务方承诺的公共 API。
    # 声明为 private 后仍可供同一 Pod target 内的 Objective-C 源码引用，但不会再被
    # CocoaPods 写入 BODebugKit-umbrella.h，从而避免调用方依赖内部类和 UIKit 分类。
    debug.private_header_files = 'Sources/BODebugKit/MLeaksFinder/**/*.h'

    debug.frameworks = 'UIKit', 'QuartzCore'

    # Debug subspec 本身即代表主动启用调试能力。显式定义 DEBUG，确保 Objective-C
    # 分类中的 +load 与 MLeaksFinder 检测逻辑不依赖 CocoaPods 的隐式构建设置。
    debug.pod_target_xcconfig = {
      'GCC_PREPROCESSOR_DEFINITIONS' => '$(inherited) DEBUG=1'
    }
  end
end
