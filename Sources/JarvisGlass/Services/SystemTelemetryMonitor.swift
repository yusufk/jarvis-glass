import Darwin
import Foundation
import Observation

/// Lightweight, Swift 6-safe macOS system telemetry sampler using Mach & BSD APIs.
/// Samples CPU load, active+wired+compressed RAM, and aggregate network throughput.
@MainActor
@Observable
final class SystemTelemetryMonitor {
    private(set) var snapshot: TelemetrySnapshot = .placeholder
    private var pollingTask: Task<Void, Never>?

    private var previousCPUTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?
    private var previousNetBytes: (rx: UInt64, tx: UInt64, time: Date)?
    private var cpuHistory: [Double] = Array(repeating: 0, count: 24)

    func start(interval: Duration = .seconds(1)) {
        guard pollingTask == nil else { return }
        sampleOnce()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { break }
                self?.sampleOnce()
            }
        }
    }

    func stop() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    private func sampleOnce() {
        let cpu = sampleCPUPercent()
        let (usedGB, totalGB) = sampleMemoryGB()
        let (downKBps, upKBps) = sampleNetworkKBps()

        cpuHistory.append(cpu)
        if cpuHistory.count > 24 {
            cpuHistory.removeFirst(cpuHistory.count - 24)
        }

        snapshot = TelemetrySnapshot(
            cpuUsagePercent: cpu,
            memoryUsedGB: usedGB,
            memoryTotalGB: totalGB,
            networkDownKBps: downKBps,
            networkUpKBps: upKBps,
            cpuHistory: cpuHistory,
            timestamp: .now
        )
    }

    private func sampleCPUPercent() -> Double {
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        var cpuLoad = host_cpu_load_info_data_t()

        let result = withUnsafeMutablePointer(to: &cpuLoad) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return snapshot.cpuUsagePercent }

        let user = UInt64(cpuLoad.cpu_ticks.0)
        let system = UInt64(cpuLoad.cpu_ticks.1)
        let idle = UInt64(cpuLoad.cpu_ticks.2)
        let nice = UInt64(cpuLoad.cpu_ticks.3)

        defer { previousCPUTicks = (user, system, idle, nice) }

        guard let prev = previousCPUTicks else { return 0 }
        let dUser = user &- prev.user
        let dSystem = system &- prev.system
        let dIdle = idle &- prev.idle
        let dNice = nice &- prev.nice
        let total = dUser + dSystem + dIdle + dNice
        guard total > 0 else { return 0 }

        return Double(dUser + dSystem + dNice) / Double(total) * 100.0
    }

    private func sampleMemoryGB() -> (used: Double, total: Double) {
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
        let totalGB = totalBytes / 1_073_741_824.0

        var vmStats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (snapshot.memoryUsedGB, totalGB) }

        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let usedPages = UInt64(vmStats.active_count)
            + UInt64(vmStats.wire_count)
            + UInt64(vmStats.compressor_page_count)
        let usedGB = Double(usedPages) * Double(pageSize) / 1_073_741_824.0
        return (min(usedGB, totalGB), totalGB)
    }

    private func sampleNetworkKBps() -> (down: Double, up: Double) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else {
            return (0, 0)
        }
        defer { freeifaddrs(ifaddr) }

        var rxBytes: UInt64 = 0
        var txBytes: UInt64 = 0

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let addr = cursor {
            let flags = Int32(addr.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp, !isLoopback, let data = addr.pointee.ifa_data,
               addr.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK) {
                let netData = data.assumingMemoryBound(to: if_data.self).pointee
                rxBytes &+= UInt64(netData.ifi_ibytes)
                txBytes &+= UInt64(netData.ifi_obytes)
            }
            cursor = addr.pointee.ifa_next
        }

        let now = Date()
        defer { previousNetBytes = (rxBytes, txBytes, now) }

        guard let prev = previousNetBytes else { return (0, 0) }
        let dt = now.timeIntervalSince(prev.time)
        guard dt > 0 else { return (0, 0) }

        let dRx = rxBytes >= prev.rx ? Double(rxBytes - prev.rx) : 0
        let dTx = txBytes >= prev.tx ? Double(txBytes - prev.tx) : 0
        return ((dRx / 1024.0) / dt, (dTx / 1024.0) / dt)
    }
}
