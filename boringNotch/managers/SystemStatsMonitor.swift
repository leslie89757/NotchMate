import Darwin
import Foundation

/// CPU, memory, disk and network counters, refreshed every two seconds.
final class SystemStatsMonitor: ObservableObject {
    static let shared = SystemStatsMonitor()

    @Published private(set) var cpuPercent: Double = 0
    @Published private(set) var memoryPercent: Double = 0
    @Published private(set) var memoryUsedBytes: UInt64 = 0
    @Published private(set) var memoryTotalBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    @Published private(set) var diskFreeBytes: Int64 = 0
    @Published private(set) var downloadBytesPerSecond: Double = 0
    @Published private(set) var uploadBytesPerSecond: Double = 0

    private var timer: Timer?
    private var previousCPUTicks: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)?
    private var previousNetwork: (down: UInt64, up: UInt64, time: TimeInterval)?

    private init() {
        _ = sampleCPU()
        _ = sampleNetworkRates()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    private func refresh() {
        if let cpu = sampleCPU() {
            let rounded = (cpu * 10).rounded() / 10
            if rounded != cpuPercent { cpuPercent = rounded }
        }

        if let memory = sampleMemory() {
            let percent = (Double(memory.used) / Double(max(1, memory.total)) * 1000).rounded() / 10
            if percent != memoryPercent { memoryPercent = percent }
            if memory.used != memoryUsedBytes { memoryUsedBytes = memory.used }
            if memory.total != memoryTotalBytes { memoryTotalBytes = memory.total }
        }

        let free = diskFree()
        if free != diskFreeBytes { diskFreeBytes = free }

        if let network = sampleNetworkRates() {
            let down = (network.down * 10).rounded() / 10
            if down != downloadBytesPerSecond { downloadBytesPerSecond = down }
            let up = (network.up * 10).rounded() / 10
            if up != uploadBytesPerSecond { uploadBytesPerSecond = up }
        }
    }

    // MARK: CPU

    private func sampleCPU() -> Double? {
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        var cpuCount: natural_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info
        else { return nil }
        defer {
            vm_deallocate(
                mach_task_self_,
                vm_address_t(UInt(bitPattern: UnsafeRawPointer(info))),
                vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            )
        }

        var user: UInt32 = 0
        var system: UInt32 = 0
        var idle: UInt32 = 0
        var nice: UInt32 = 0
        for cpu in 0..<Int(cpuCount) {
            let base = cpu * Int(CPU_STATE_MAX)
            user &+= UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])
            system &+= UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)])
            idle &+= UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])
            nice &+= UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)])
        }

        let previous = previousCPUTicks
        previousCPUTicks = (user, system, idle, nice)
        guard let previous else { return nil }

        let userDelta = Double(user &- previous.user)
        let systemDelta = Double(system &- previous.system)
        let idleDelta = Double(idle &- previous.idle)
        let niceDelta = Double(nice &- previous.nice)
        let total = userDelta + systemDelta + idleDelta + niceDelta
        guard total > 0 else { return nil }
        return (userDelta + systemDelta + niceDelta) / total * 100
    }

    // MARK: Memory

    private func sampleMemory() -> (used: UInt64, total: UInt64)? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let pageSize = UInt64(vm_kernel_page_size)
        let active = UInt64(stats.active_count) * pageSize
        let wired = UInt64(stats.wire_count) * pageSize
        let compressed = UInt64(stats.compressor_page_count) * pageSize
        let total = ProcessInfo.processInfo.physicalMemory
        let used = min(total, active + wired + compressed)
        return (used, total)
    }

    // MARK: Disk

    private func diskFree() -> Int64 {
        let home = NSHomeDirectory()
        let url = URL(fileURLWithPath: home)
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let capacity = values.volumeAvailableCapacityForImportantUsage, capacity > 0 {
            return capacity
        }
        if let attributes = try? FileManager.default.attributesOfFileSystem(forPath: home),
           let free = attributes[.systemFreeSize] as? NSNumber {
            return free.int64Value
        }
        return 0
    }

    // MARK: Network

    private func sampleNetworkRates() -> (down: Double, up: Double)? {
        guard let counters = networkCounters() else { return nil }
        let now = Date().timeIntervalSince1970
        defer { previousNetwork = (counters.down, counters.up, now) }
        guard let previous = previousNetwork else { return nil }
        let elapsed = max(0.1, now - previous.time)
        let down = counters.down >= previous.down ? Double(counters.down - previous.down) / elapsed : 0
        let up = counters.up >= previous.up ? Double(counters.up - previous.up) / elapsed : 0
        return (down, up)
    }

    private func networkCounters() -> (down: UInt64, up: UInt64)? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return nil }
        defer { freeifaddrs(addresses) }

        var down: UInt64 = 0
        var up: UInt64 = 0
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let interface = pointer {
            let entry = interface.pointee
            defer { pointer = entry.ifa_next }
            guard let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  let data = entry.ifa_data?.assumingMemoryBound(to: if_data.self)
            else { continue }

            let name = String(cString: entry.ifa_name)
            let ignored = ["lo", "utun", "awdl", "llw", "gif", "stf", "bridge", "ap"]
            guard !ignored.contains(where: { name.hasPrefix($0) }) else { continue }

            down &+= UInt64(data.pointee.ifi_ibytes)
            up &+= UInt64(data.pointee.ifi_obytes)
        }
        return (down, up)
    }
}
