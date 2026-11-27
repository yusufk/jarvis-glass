import SwiftUI

/// Card 1 (TEL.01): Live macOS System Telemetry with segmented meters,
/// radial CPU gauge, tick ruler, and network I/O readouts.
struct SystemTelemetryCard: View {
    let telemetry: SystemTelemetryMonitor
    var code: String = "TEL.01"
    var title: String = "SYSTEM TELEMETRY"
    @State private var isHovered = false

    var body: some View {
        let snap = telemetry.snapshot
        let cpuFraction = min(max(snap.cpuUsagePercent / 100.0, 0), 1)
        let cpuSignal: Color = snap.cpuUsagePercent >= 90
            ? JarvisTheme.redAlert
            : (snap.cpuUsagePercent >= 78 ? JarvisTheme.amberWarning : JarvisTheme.cyanAccent)

        VStack(alignment: .leading, spacing: 12) {
            cardHeader(code: code, title: title, isAlert: snap.cpuUsagePercent >= 78)

            // Radial CPU instrument + sparkline
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.10), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: cpuFraction)
                        .stroke(
                            cpuSignal,
                            style: StrokeStyle(lineWidth: 3, lineCap: .butt)
                        )
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(String(format: "%02.0f", snap.cpuUsagePercent))
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text("CPU%")
                            .font(.system(size: 8, weight: .semibold, design: .monospaced))
                            .foregroundStyle(cpuSignal)
                    }
                }
                .frame(width: 58, height: 58)

                VStack(alignment: .leading, spacing: 4) {
                    Text("LOAD HISTORY")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    SparklineView(values: snap.cpuHistory, strokeColor: cpuSignal)
                        .frame(height: 36)
                    TickRulerView(tickCount: 19)
                }
            }

            // Segmented Memory Meter
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("MEMORY ALLOC")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f / %.0f GB", snap.memoryUsedGB, snap.memoryTotalGB))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }

                SegmentedMeterView(fraction: snap.memoryUsageFraction, segments: 20)
                TickRulerView(tickCount: 21)
            }

            // Network I/O
            HStack(spacing: 8) {
                netMetricTile(
                    label: "RX DOWN",
                    symbol: "arrow.down",
                    value: formatRate(snap.networkDownKBps)
                )
                netMetricTile(
                    label: "TX UP",
                    symbol: "arrow.up",
                    value: formatRate(snap.networkUpKBps)
                )
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .jarvisGlass(in: ChamferedRect(cut: JarvisTheme.cardChamfer))
        .overlay(CornerBracketsOverlay(length: 9, isHovered: isHovered))
        .onHover { isHovered = $0 }
    }

    private func cardHeader(code: String, title: String, isAlert: Bool) -> some View {
        HStack(spacing: 6) {
            Text(code)
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(JarvisTheme.cyanAccent)
            Text("// \(title)")
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .tracking(1.0)
                .foregroundStyle(.white.opacity(0.82))
            Spacer()
            Circle()
                .fill(isAlert ? JarvisTheme.amberWarning : JarvisTheme.cyanAccent)
                .frame(width: 6, height: 6)
        }
    }

    private func netMetricTile(label: String, symbol: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(JarvisTheme.cyanAccent)
                Text(label)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.04), in: ChamferedRect(cut: 6))
        .overlay(
            ChamferedRect(cut: 6)
                .strokeBorder(JarvisTheme.cyanAccent.opacity(0.18), lineWidth: 1)
        )
    }

    private func formatRate(_ kbps: Double) -> String {
        if kbps >= 1024 {
            return String(format: "%.1f MB/s", kbps / 1024.0)
        }
        return String(format: "%.0f KB/s", kbps)
    }
}

private struct SparklineView: View {
    let values: [Double]
    let strokeColor: Color

    var body: some View {
        GeometryReader { proxy in
            let maxVal = max(values.max() ?? 100, 25)
            let count = max(values.count, 2)
            let stepX = proxy.size.width / CGFloat(count - 1)

            Path { path in
                for (index, val) in values.enumerated() {
                    let x = CGFloat(index) * stepX
                    let normalized = min(max(val / maxVal, 0), 1)
                    let y = proxy.size.height * (1 - normalized)
                    if index == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(
                strokeColor,
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            )
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.03), in: ChamferedRect(cut: 5))
        .overlay(
            ChamferedRect(cut: 5)
                .strokeBorder(JarvisTheme.cyanAccent.opacity(0.18), lineWidth: 1)
        )
    }
}
