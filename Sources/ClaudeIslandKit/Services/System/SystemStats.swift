import Darwin
import Foundation
import Observation

/// Lightweight system readings for the island: RAM, CPU and memory used by Claude Code sessions.
public struct SystemSnapshot: Equatable, Sendable {
    public var memoryUsed: UInt64
    public var memoryTotal: UInt64
    public var cpuUsage: Double?        // 0...1, nil on the first sample
    public var claudeMemory: UInt64     // resident memory of live Claude Code sessions
    public var claudeProcesses: Int

    public var memoryFraction: Double { memoryTotal > 0 ? Double(memoryUsed) / Double(memoryTotal) : 0 }
}

public enum SystemStats {
    /// "Used" like Activity Monitor: app (active + inactive − purgeable is close enough) + wired + compressed.
    public static func memory() -> (used: UInt64, total: UInt64) {
        let total = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return (0, total) }
        let page = UInt64(getpagesize())
        let app = UInt64(stats.internal_page_count) &- UInt64(stats.purgeable_count)
        let used = (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
        return (min(used, total), total)
    }

    public struct CPUTicks: Sendable { var user, system, idle, nice: UInt64 }

    public static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        return CPUTicks(user: UInt64(info.cpu_ticks.0), system: UInt64(info.cpu_ticks.1),
                        idle: UInt64(info.cpu_ticks.2), nice: UInt64(info.cpu_ticks.3))
    }

    public static func cpuUsage(from a: CPUTicks, to b: CPUTicks) -> Double? {
        let busy = (b.user &- a.user) + (b.system &- a.system) + (b.nice &- a.nice)
        let total = busy + (b.idle &- a.idle)
        return total > 0 ? Double(busy) / Double(total) : nil
    }

    /// Resident memory of a process (bytes), via proc_pidinfo.
    public static func residentMemory(of pid: pid_t) -> UInt64 {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return 0 }
        return info.pti_resident_size
    }

    public static func format(bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824
        if gb >= 1 { return String(format: "%.1f GB", gb) }
        return String(format: "%.0f MB", Double(bytes) / 1_048_576)
    }
}

/// Samples system stats every few seconds while someone is looking.
@MainActor
@Observable
public final class SystemStatsMonitor {
    public private(set) var snapshot: SystemSnapshot?
    @ObservationIgnored private var lastTicks: SystemStats.CPUTicks?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored public var sessionPIDs: () -> [pid_t] = { [] }

    public init() {}

    public func start(interval: TimeInterval = 2.5) {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.sample()
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    public func stop() { task?.cancel(); task = nil }

    func sample() {
        let mem = SystemStats.memory()
        let ticks = SystemStats.cpuTicks()
        let cpu = zip2(lastTicks, ticks).flatMap { SystemStats.cpuUsage(from: $0.0, to: $0.1) }
        lastTicks = ticks
        let pids = sessionPIDs()
        snapshot = SystemSnapshot(memoryUsed: mem.used, memoryTotal: mem.total, cpuUsage: cpu ?? snapshot?.cpuUsage,
                                  claudeMemory: pids.reduce(0) { $0 + SystemStats.residentMemory(of: $1) },
                                  claudeProcesses: pids.count)
    }

    private func zip2<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
        guard let a, let b else { return nil }
        return (a, b)
    }
}
