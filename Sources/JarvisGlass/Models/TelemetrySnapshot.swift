import Foundation

struct TelemetrySnapshot: Sendable, Equatable {
    var cpuUsagePercent: Double
    var memoryUsedGB: Double
    var memoryTotalGB: Double
    var networkDownKBps: Double
    var networkUpKBps: Double
    var cpuHistory: [Double]
    var timestamp: Date

    var memoryUsageFraction: Double {
        guard memoryTotalGB > 0 else { return 0 }
        return min(max(memoryUsedGB / memoryTotalGB, 0), 1)
    }

    static let placeholder = TelemetrySnapshot(
        cpuUsagePercent: 0,
        memoryUsedGB: 0,
        memoryTotalGB: 16,
        networkDownKBps: 0,
        networkUpKBps: 0,
        cpuHistory: Array(repeating: 0, count: 24),
        timestamp: .now
    )
}
