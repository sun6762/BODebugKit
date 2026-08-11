//
//  MLeaksFinderHooker.m
//  MyApp2
//

#import "MLeaksFinderHooker.h"

#import "MLeaksMessenger.h"
#import "UIApplication+MemoryLeak.h"
#import "UINavigationController+MemoryLeak.h"
#import "UITouch+MemoryLeak.h"
#import "UIViewController+MemoryLeak.h"

static NSString *const kLeaksEnabled = @"kLeaksEnabled";

@implementation MLeaksFinderHooker

+ (void)hook {
    BOOL leaksEnabled = [[NSUserDefaults standardUserDefaults] boolForKey:kLeaksEnabled];
    if (leaksEnabled) {
        return;
    }
    [UIApplication hook];
    [UINavigationController hook];
    [UITouch hook];
    [UIViewController hook];
    
    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kLeaksEnabled];

    // 仅调试可见的启停提示，避免依赖额外的 UI 组件库。
    NSLog(@"[MLeaksFinder] 已启动内存泄漏检测");
}

+ (void)unhook {
    BOOL leaksEnabled = [[NSUserDefaults standardUserDefaults] boolForKey:kLeaksEnabled];
    if (!leaksEnabled) {
        return;
    }
    [UIApplication unhook];
    [UINavigationController unhook];
    [UITouch unhook];
    [UIViewController unhook];
    
    [[NSUserDefaults standardUserDefaults] setBool:NO forKey:kLeaksEnabled];

    // 仅调试可见的启停提示，避免依赖额外的 UI 组件库。
    NSLog(@"[MLeaksFinder] 已关闭内存泄漏检测");
}

@end
