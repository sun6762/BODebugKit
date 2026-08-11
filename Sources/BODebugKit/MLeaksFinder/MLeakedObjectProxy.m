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

#import "MLeakedObjectProxy.h"
#import "MLeaksFinder.h"
#import "MLeaksMessenger.h"
#import "NSObject+MemoryLeak.h"
#import <objc/runtime.h>

#if _INTERNAL_MLF_RC_ENABLED
#import <FBRetainCycleDetector/FBRetainCycleDetector.h>
#endif

static NSMutableSet *leakedObjectPtrs;

@interface MLeakedObjectProxy ()
@property (nonatomic, strong) NSNumber *objectPtr;
@property (nonatomic, strong) NSArray *viewStack;
#if _INTERNAL_MLF_RC_ENABLED
- (void)detectRetainCycle:(id)object;
#endif
@end

@implementation MLeakedObjectProxy

+ (BOOL)isAnyObjectLeakedAtPtrs:(NSSet *)ptrs {
    NSAssert([NSThread isMainThread], @"Must be in main thread.");
    
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        leakedObjectPtrs = [[NSMutableSet alloc] init];
    });
    
    if (!ptrs.count) {
        return NO;
    }
    if ([leakedObjectPtrs intersectsSet:ptrs]) {
        return YES;
    } else {
        return NO;
    }
}

+ (void)addLeakedObject:(id)object {
    NSAssert([NSThread isMainThread], @"Must be in main thread.");
    
    MLeakedObjectProxy *proxy = [[MLeakedObjectProxy alloc] init];
    proxy.objectPtr = @((uintptr_t)object);
    proxy.viewStack = [object viewStack];
    static const void *const kLeakedObjectProxyKey = &kLeakedObjectProxyKey;
    objc_setAssociatedObject(object, kLeakedObjectProxyKey, proxy, OBJC_ASSOCIATION_RETAIN);
    
    [leakedObjectPtrs addObject:proxy.objectPtr];
    
    // 提前创建并取得本次泄漏日志文件路径，通过通知交给 Swift 弹窗展示器输出。
    NSString *logFilePath = [MLeaksMessenger leakLogFilePath];
    NSMutableDictionary *userInfo = [NSMutableDictionary dictionaryWithObject:proxy.objectPtr
                                                                        forKey:@"MLMemoryLeakObjectPointer"];
    if (logFilePath.length > 0) {
        userInfo[@"MLMemoryLeakLogFilePath"] = logFilePath;
    }

    // this notification is custom supplement.
    [[NSNotificationCenter defaultCenter] postNotificationName:@"MLFindedMemoryLeaksNotification"
                                                        object:proxy.viewStack
                                                      userInfo:userInfo];
    
    // Swift 侧负责弹窗；Messenger 统一输出控制台并将泄漏详情写入沙盒日志。
    [MLeaksMessenger toastWithTitle:@"Memory Leak"
                            message:[NSString stringWithFormat:@"%@", proxy.viewStack]
                        viewPointer:[NSString stringWithFormat:@"%@", proxy.objectPtr]
                            logOnly:NO];

#if _INTERNAL_MLF_RC_ENABLED
    [proxy detectRetainCycle:object];
#endif
}

- (void)dealloc {
    NSNumber *objectPtr = _objectPtr;
    NSArray *viewStack = _viewStack;
    
    // this notification is custom supplement.
    [[NSNotificationCenter defaultCenter] postNotificationName:@"MLFindedMemoryDeallocatedNotification" object:viewStack];

    dispatch_async(dispatch_get_main_queue(), ^{
        [MLeaksMessenger toastWithTitle:@"Object Deallocated"
                                message:[NSString stringWithFormat:@"%@", viewStack]
                            viewPointer:[NSString stringWithFormat:@"%@", objectPtr]
                                logOnly:NO];
        [leakedObjectPtrs removeObject:objectPtr];
    });
}

#if _INTERNAL_MLF_RC_ENABLED
- (void)detectRetainCycle:(id)object {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        FBRetainCycleDetector *detector = [FBRetainCycleDetector new];
        [detector addCandidate:object];
        NSSet *retainCycles = [detector findRetainCyclesWithMaxCycleLength:20];
        
        BOOL hasFound = NO;
        for (NSArray *retainCycle in retainCycles) {
            NSInteger index = 0;
            for (FBObjectiveCGraphElement *element in retainCycle) {
                if (element.object == object) {
                    NSArray *shiftedRetainCycle = [self shiftArray:retainCycle toIndex:index];
                    
                    // this notification is custom supplement.
                    [[NSNotificationCenter defaultCenter] postNotificationName:@"MLFindedRetainCycleNotification" object:shiftedRetainCycle];
                    
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [MLeaksMessenger toastWithTitle:@"Retain Cycle"
                                                message:[NSString stringWithFormat:@"%@", shiftedRetainCycle]
                                            viewPointer:@""
                                                logOnly:YES];
                    });
                    hasFound = YES;
                    break;
                }
                
                ++index;
            }
            if (hasFound) {
                break;
            }
        }
        if (!hasFound) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [MLeaksMessenger toastWithTitle:@"Retain Cycle"
                                        message:@"Fail to find a retain cycle"
                                    viewPointer:@""
                                        logOnly:YES];
            });
        }
    });
}

- (NSArray *)shiftArray:(NSArray *)array toIndex:(NSInteger)index {
    if (index == 0) {
        return array;
    }
    
    NSRange range = NSMakeRange(index, array.count - index);
    NSMutableArray *result = [[array subarrayWithRange:range] mutableCopy];
    [result addObjectsFromArray:[array subarrayWithRange:NSMakeRange(0, index)]];
    return result;
}
#endif

@end
