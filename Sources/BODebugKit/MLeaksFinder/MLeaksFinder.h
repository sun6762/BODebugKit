/**
 * Tencent is pleased to support the open source community by making MLeaksFinder available.
 *
 * Copyright (C) 2017 THL A29 Limited, a Tencent company. All rights reserved.
 *
 * Licensed under the BSD 3-Clause License (the "License"); you may not use this file except in compliance with the License. You may obtain a copy of the License at
 *
 * https://opensource.org/licenses/BSD-3-Clause
 *
 * Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the License for the specific language governing permissions and limitations under the License.
 */

#import "NSObject+MemoryLeak.h"

// 内存泄漏检测仅在 Debug 构建启用；Release 构建完全不含检测与 swizzle 代码。
// _INTERNAL_MLF_ENABLED    控制 MLeaksFinder 的 UIViewController/UIView 释放追踪。
// _INTERNAL_MLF_RC_ENABLED 控制发现疑似泄漏后，是否用 FBRetainCycleDetector 输出循环引用链；
//                          本项目未集成 FBRetainCycleDetector，故始终关闭该功能。
#if DEBUG
#define _INTERNAL_MLF_ENABLED 1
#else
#define _INTERNAL_MLF_ENABLED 0
#endif
#define _INTERNAL_MLF_RC_ENABLED 0
