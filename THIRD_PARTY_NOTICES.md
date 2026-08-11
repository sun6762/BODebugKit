# 第三方组件声明

本项目包含以下第三方开源组件。分发本项目（源码或二进制形式）时，必须一并保留
本文件及各组件对应的许可证声明。

## MLeaksFinder

- 用途：iOS 运行期内存泄漏检测（UIViewController / UIView 等对象的释放追踪）。
- 版权：Copyright (C) 2017 THL A29 Limited, a Tencent company. All rights reserved.
- 许可证：BSD 3-Clause License
- 许可证全文：见 `MyApp2/MLeaksFinder/LICENSE`
- 原始项目：https://github.com/Tencent/MLeaksFinder
- 位置：`MyApp2/MLeaksFinder/`

### 本项目对 MLeaksFinder 的修改

在保留原始版权声明的前提下，本项目对该组件做了如下改动：

- 移除了对外部组件库 `BFCUIKit`（`BFCToast`）和埋点上报库 `BFCMikoto` 的依赖，
  改为使用系统 `NSLog` 与本地沙盒文件记录，不再向任何外部服务上报数据。
- 移除了对 `FBRetainCycleDetector` 的可选依赖，循环引用检测开关
  （`_INTERNAL_MLF_RC_ENABLED`）恒为关闭。
- `MLeaksFinderHooker` 文件头中与原始许可证无关的第三方署名信息已做中性化处理。
- 检测启停改为随构建配置生效：仅在 Debug 构建启用。

上述修改均不改变 MLeaksFinder 的 BSD 3-Clause 许可证义务。
