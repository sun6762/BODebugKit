//
//  UIDevice+Performance.swift
//  MyApp2
//

import Darwin
import UIKit

/// 一次 App 进程性能采样的结果。
///
/// 两个字段分别保留失败状态，避免单个 Mach API 失败时丢弃另一个有效指标。
struct BOAppPerformanceSnapshot: Sendable {
    let cpuUsage: Double?
    let memoryFootprint: UInt64?
}

/// 不依赖 UIKit 状态的进程性能采样器，可安全地放到后台串行队列执行。
enum BOAppPerformanceSampler {

    /// 在同一次后台任务中读取 CPU 和物理内存，供悬浮球统一刷新。
    static func sample() -> BOAppPerformanceSnapshot {
        BOAppPerformanceSnapshot(
            cpuUsage: currentCPUUsage(),
            memoryFootprint: currentMemoryFootprint()
        )
    }

    /// 当前 App 的 CPU 使用率，单位为百分比。
    ///
    /// 该值是当前进程中所有非空闲线程 `cpu_usage` 的总和。
    /// 多核设备上多个线程同时运行时，结果可能超过 100%。
    /// Mach API 调用失败时返回 `nil`。
    static func currentCPUUsage() -> Double? {
        var threadList: thread_act_array_t?
        var threadCount: mach_msg_type_number_t = 0

        let task = mach_task_self_
        let result = task_threads(task, &threadList, &threadCount)

        guard result == KERN_SUCCESS, let threadList else {
            return nil
        }

        defer {
            // task_threads 会为每个线程返回一个 Mach send right，使用后需要逐一释放。
            for index in 0..<Int(threadCount) {
                mach_port_deallocate(task, threadList[index])
            }

            // task_threads 返回的线程数组由内核分配，需要通过 vm_deallocate 释放。
            let threadListSize = vm_size_t(Int(threadCount) * MemoryLayout<thread_t>.stride)
            vm_deallocate(
                task,
                vm_address_t(UInt(bitPattern: threadList)),
                threadListSize
            )
        }

        var totalCPUUsage = 0.0

        for index in 0..<Int(threadCount) {
            var threadInfo = thread_basic_info_data_t()
            // THREAD_BASIC_INFO_COUNT 是 C 的 sizeof 宏，Swift 中使用 MemoryLayout 等价计算。
            var threadInfoCount = mach_msg_type_number_t(
                MemoryLayout<thread_basic_info_data_t>.size / MemoryLayout<natural_t>.size
            )

            let infoResult = withUnsafeMutablePointer(to: &threadInfo) { pointer in
                pointer.withMemoryRebound(
                    to: integer_t.self,
                    capacity: Int(threadInfoCount)
                ) { reboundPointer in
                    thread_info(
                        threadList[index],
                        thread_flavor_t(THREAD_BASIC_INFO),
                        reboundPointer,
                        &threadInfoCount
                    )
                }
            }

            guard infoResult == KERN_SUCCESS else { continue }
            guard (threadInfo.flags & TH_FLAGS_IDLE) == 0 else { continue }

            totalCPUUsage += Double(threadInfo.cpu_usage) / Double(TH_USAGE_SCALE) * 100
        }

        return totalCPUUsage
    }

    /// 当前 App 的物理内存占用，单位为字节。
    ///
    /// 使用 `TASK_VM_INFO` 获取 `phys_footprint`。相比 `resident_size`，
    /// `phys_footprint` 更接近系统用于衡量 App 内存压力的实际占用。
    /// Mach API 调用失败时返回 `nil`。
    static func currentMemoryFootprint() -> UInt64? {
        var taskInfo = task_vm_info_data_t()
        var taskInfoCount = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )

        let result = withUnsafeMutablePointer(to: &taskInfo) { pointer in
            pointer.withMemoryRebound(
                to: integer_t.self,
                capacity: Int(taskInfoCount)
            ) { reboundPointer in
                task_info(
                    mach_task_self_,
                    task_flavor_t(TASK_VM_INFO),
                    reboundPointer,
                    &taskInfoCount
                )
            }
        }

        guard result == KERN_SUCCESS else {
            return nil
        }

        return UInt64(taskInfo.phys_footprint)
    }
}

extension UIDevice {

    /// 当前 App 的 CPU 使用率，单位为百分比。
    ///
    /// 该值是当前进程中所有非空闲线程 `cpu_usage` 的总和。
    /// 多核设备上多个线程同时运行时，结果可能超过 100%。
    /// Mach API 调用失败时返回 `nil`。
    var appCPUUsage: Double? {
        BOAppPerformanceSampler.currentCPUUsage()
    }

    /// 当前 App 的物理内存占用，单位为字节。
    ///
    /// 使用 `TASK_VM_INFO` 获取 `phys_footprint`。相比 `resident_size`，
    /// `phys_footprint` 更接近系统用于衡量 App 内存压力的实际占用。
    /// Mach API 调用失败时返回 `nil`。
    var appMemoryFootprint: UInt64? {
        BOAppPerformanceSampler.currentMemoryFootprint()
    }
}
