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
 *
 * Modified from the original MLeaksFinder: 移除了对 BFCUIKit / BFCMikoto 的外部依赖，
 * 改为仅使用 NSLog 与本地沙盒记录，不向外部服务上报数据。详见 THIRD_PARTY_NOTICES.md。
 */

#import "MLeaksMessenger.h"

@implementation MLeaksMessenger

+ (void)toastWithTitle:(NSString *)title message:(NSString *)message viewPointer:(NSString *)viewPointer logOnly:(BOOL)logOnly {
    // 泄漏信息统一打到控制台并落地到沙盒文件；不依赖额外的 UI 组件库，也不向外部服务上报。
    NSDictionary *dict = @{@"leak_title":title?:@"",
                           @"leak_trace":message?:@"",
                           @"leak_pointer":viewPointer?:@""};
    NSLog(@"[MLeaksFinder] %@ : %@", title, message);
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [self writeToSandbox:dict];
    });
}

+ (void)writeToSandbox:(NSDictionary *)dict {
    NSString *filePath = [self leakLogFilePath];
    if (!filePath) {
        return;
    }
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateFormat = @"HH:mm:ss";
    params[@"time"] = [formatter stringFromDate:[NSDate date]];
    [params addEntriesFromDictionary:dict];
    NSData *data = [NSJSONSerialization dataWithJSONObject:params options:NSJSONWritingPrettyPrinted error:nil];
    NSFileHandle *fileHandle = [NSFileHandle fileHandleForUpdatingAtPath:filePath];
    [fileHandle seekToEndOfFile];
    [fileHandle writeData:data];
    [fileHandle closeFile];
    NSLog(@"[MLeaksFinder] writeToSandbox: %@, dict: %@", filePath, params);
}

+ (nullable NSString *)leakLogFilePath {
    NSString *documentsPath = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    NSString *subFolder = [documentsPath stringByAppendingPathComponent:@"MLeaksFinder"];
    BOOL isDirectory = YES;
    BOOL subFolderExists = [[NSFileManager defaultManager] fileExistsAtPath:subFolder isDirectory:&isDirectory];
    NSError *error = nil;
    if (!subFolderExists) {
        [[NSFileManager defaultManager] createDirectoryAtPath:subFolder withIntermediateDirectories:YES attributes:nil error:&error];
    }
    if (error) {
        return nil;
    }
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"yyyy_MM_dd_HH";
    NSString *fileName = [NSString stringWithFormat:@"%@%@", @"MLeaksFinder_", [formatter stringFromDate:[NSDate date]]];
    NSString *filePath = [subFolder stringByAppendingPathComponent:fileName];
    BOOL fileExists = [[NSFileManager defaultManager] fileExistsAtPath:filePath];
    if (!fileExists) {
        [[NSFileManager defaultManager] createFileAtPath:filePath contents:nil attributes:nil];
    }
    return filePath;
}

@end
