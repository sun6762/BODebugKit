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

#import "UITouch+MemoryLeak.h"
#import <objc/runtime.h>

extern const void *const kLatestSenderKey;

@implementation UITouch (MemoryLeak)
#if _INTERNAL_MLF_ENABLED

+ (void)load {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        [self swizzleSEL:@selector(setView:) withSEL:@selector(swizzled_setView:)];
    });
}
#endif

static BOOL _hooked = NO;

+ (void)hook {
    if (_hooked) return;
    _hooked = YES;
    [self swizzle];
}

+ (void)unhook {
    if (!_hooked) return;
    _hooked = NO;
    [self swizzle];
}

+ (void)swizzle {
    [self swizzleSEL:@selector(setView:) withSEL:@selector(swizzled_setView:)];
}

- (void)swizzled_setView:(UIView *)view {
    [self swizzled_setView:view];
    
    if (view) {
        objc_setAssociatedObject([UIApplication sharedApplication],
                                 kLatestSenderKey,
                                 @((uintptr_t)view),
                                 OBJC_ASSOCIATION_RETAIN);
    }
}

@end
