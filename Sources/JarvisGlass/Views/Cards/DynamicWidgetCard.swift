import SwiftUI

/// Renders any `HUDWidget` (built-in or dynamically created via chat/JSON) inside
/// the single `GlassEffectContainer`, with hover controls to resize or dismiss.
struct DynamicWidgetView: View {
    let widget: HUDWidget
    let telemetry: SystemTelemetryMonitor
    let harness: HarnessStore
    let layoutStore: HUDLayoutStore
    let namespace: Namespace.ID

    @State private var isHovered = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            widgetBody
                .frame(width: widget.width.points)
                .frame(maxHeight: .infinity)
                .jarvisGlassID(widget.id, in: namespace)

            if isHovered {
                HStack(spacing: 4) {
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                            layoutStore.cycleWidth(widgetID: widget.id)
                        }
                    } label: {
                        Image(systemName: "arrow.left.and.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(JarvisTheme.cyanAccent)
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .jarvisGlass(in: ChamferedRect(cut: 4), interactive: true)
                    .help("Cycle Width (\(widget.width.rawValue))")

                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                            _ = layoutStore.apply(.remove(id: widget.id))
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .jarvisGlass(in: ChamferedRect(cut: 4), interactive: true)
                    .help("Remove \(widget.id)")
                }
                .padding(.top, 9)
                .padding(.trailing, 10)
                .transition(.opacity)
            }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }

    @ViewBuilder
    private var widgetBody: some View {
        switch widget.kind {
        case .systemTelemetry:
            SystemTelemetryCard(telemetry: telemetry, code: widget.code, title: widget.title)
        case .harnessOps:
            ActiveContextCard(harness: harness, code: widget.code, title: widget.title)
        case .liveTranscript:
            LiveTranscriptCard(harness: harness, code: widget.code, title: widget.title)
        case .metricGauge(let payload):
            DynamicMetricGaugeCard(widget: widget, payload: payload)
        case .checklist(let payload):
            DynamicChecklistCard(widget: widget, payload: payload, layoutStore: layoutStore)
        case .keyValue(let payload):
            DynamicKeyValueCard(widget: widget, payload: payload)
        case .statusBanner(let payload):
            DynamicStatusBannerCard(widget: widget, payload: payload)
        case .customPanel(let payload):
            DynamicCustomPanelCard(widget: widget, payload: payload, harness: harness)
        }
    }
}

// MARK: - Dynamic Metric Gauge Card

private struct DynamicMetricGaugeCard: View {
    let widget: HUDWidget
    let payload: MetricGaugePayload
    @State private var isHovered = false

    var body: some View {
        let signalColor: Color = {
            if payload.fraction >= payload.criticalThreshold { return JarvisTheme.redAlert }
            if payload.fraction >= payload.warningThreshold { return JarvisTheme.amberWarning }
            return JarvisTheme.cyanAccent
        }()

        VStack(alignment: .leading, spacing: 12) {
            dynamicHeader(code: widget.code, title: widget.title, accent: signalColor)

            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.10), lineWidth: 3.5)
                    Circle()
                        .trim(from: 0, to: payload.fraction)
                        .stroke(signalColor, style: StrokeStyle(lineWidth: 3.5, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(String(format: "%.0f", payload.value))
                            .font(.system(size: 17, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text(payload.unit)
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(signalColor)
                    }
                }
                .frame(width: 68, height: 68)

                VStack(alignment: .leading, spacing: 4) {
                    Text(payload.subtitle)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(String(format: "%.1f / %.0f %@", payload.value, payload.maxValue, payload.unit))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text("ID: \(widget.id)")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(JarvisTheme.cyanAccent.opacity(0.75))
                }
            }

            SegmentedMeterView(
                fraction: payload.fraction,
                segments: 18,
                warningThreshold: payload.warningThreshold,
                criticalThreshold: payload.criticalThreshold
            )
            TickRulerView(tickCount: 19)

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .jarvisGlass(in: ChamferedRect(cut: JarvisTheme.cardChamfer))
        .overlay(CornerBracketsOverlay(length: 9, color: signalColor, isHovered: isHovered))
        .onHover { isHovered = $0 }
    }
}

// MARK: - Dynamic Checklist Card

private struct DynamicChecklistCard: View {
    let widget: HUDWidget
    let payload: ChecklistPayload
    let layoutStore: HUDLayoutStore
    @State private var isHovered = false

    var body: some View {
        let completed = payload.items.filter(\.isDone).count
        let fraction = payload.items.isEmpty ? 0 : Double(completed) / Double(payload.items.count)

        VStack(alignment: .leading, spacing: 10) {
            dynamicHeader(code: widget.code, title: widget.title, accent: JarvisTheme.cyanAccent)

            HStack {
                Text("PROGRESS")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(completed)/\(payload.items.count)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(JarvisTheme.cyanAccent)
            }

            SegmentedMeterView(fraction: fraction, segments: 14, warningThreshold: 1.1, criticalThreshold: 1.1)

            ScrollView(.vertical) {
                VStack(spacing: 6) {
                    ForEach(payload.items) { item in
                        Button {
                            withAnimation(.easeOut(duration: 0.16)) {
                                layoutStore.toggleChecklistItem(widgetID: widget.id, itemID: item.id)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: item.isDone ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(item.isDone ? JarvisTheme.cyanAccent : .white.opacity(0.55))
                                Text(item.title)
                                    .font(.system(size: 12))
                                    .foregroundStyle(item.isDone ? .white.opacity(0.45) : .white.opacity(0.9))
                                    .strikethrough(item.isDone)
                                    .lineLimit(2)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.03), in: ChamferedRect(cut: 5))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .jarvisGlass(in: ChamferedRect(cut: JarvisTheme.cardChamfer))
        .overlay(CornerBracketsOverlay(length: 9, isHovered: isHovered))
        .onHover { isHovered = $0 }
    }
}

// MARK: - Dynamic Key-Value Matrix Card

private struct DynamicKeyValueCard: View {
    let widget: HUDWidget
    let payload: KeyValuePayload
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            dynamicHeader(code: widget.code, title: widget.title, accent: JarvisTheme.cyanAccent)

            ScrollView(.vertical) {
                VStack(spacing: 6) {
                    ForEach(payload.rows) { row in
                        HStack {
                            Text(row.key)
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 8)
                            Text(row.value)
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.03), in: ChamferedRect(cut: 5))
                        .overlay(
                            ChamferedRect(cut: 5)
                                .strokeBorder(JarvisTheme.cyanAccent.opacity(0.16), lineWidth: 1)
                        )
                    }
                }
            }

            TickRulerView(tickCount: 19)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .jarvisGlass(in: ChamferedRect(cut: JarvisTheme.cardChamfer))
        .overlay(CornerBracketsOverlay(length: 9, isHovered: isHovered))
        .onHover { isHovered = $0 }
    }
}

// MARK: - Dynamic Status Banner Card

private struct DynamicStatusBannerCard: View {
    let widget: HUDWidget
    let payload: StatusBannerPayload
    @State private var isHovered = false

    var body: some View {
        let signalColor: Color = switch payload.severity {
        case .nominal: JarvisTheme.cyanAccent
        case .warning: JarvisTheme.amberWarning
        case .critical: JarvisTheme.redAlert
        }

        VStack(alignment: .leading, spacing: 12) {
            dynamicHeader(code: widget.code, title: widget.title, accent: signalColor)

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: payload.severity == .nominal ? "info.circle" : "exclamationmark.triangle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(signalColor)

                Text(payload.message)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(signalColor.opacity(0.08), in: ChamferedRect(cut: 7))
            .overlay(
                ChamferedRect(cut: 7)
                    .strokeBorder(signalColor.opacity(0.45), lineWidth: 1)
            )

            Text(payload.detail)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)
            TickRulerView(tickCount: 19)
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .jarvisGlass(in: ChamferedRect(cut: JarvisTheme.cardChamfer))
        .overlay(CornerBracketsOverlay(length: 9, color: signalColor, isHovered: isHovered))
        .onHover { isHovered = $0 }
    }
}

// MARK: - Dynamic Composable Custom Panel Card

private struct DynamicCustomPanelCard: View {
    let widget: HUDWidget
    let payload: CustomPanelPayload
    let harness: HarnessStore
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            dynamicHeader(code: widget.code, title: widget.title, accent: JarvisTheme.cyanAccent)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(payload.blocks) { block in
                        blockView(block)
                    }
                }
            }

            Spacer(minLength: 0)
            TickRulerView(tickCount: 19)
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .jarvisGlass(in: ChamferedRect(cut: JarvisTheme.cardChamfer))
        .overlay(CornerBracketsOverlay(length: 9, isHovered: isHovered))
        .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private func blockView(_ block: HUDBlock) -> some View {
        switch block {
        case .text(_, let content, let monospaced):
            Text(content)
                .font(monospaced ? .system(size: 11.5, design: .monospaced) : .system(size: 12))
                .foregroundStyle(.white.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)

        case .metric(_, let label, let value, let maxValue, let unit):
            let fraction = maxValue > 0 ? min(max(value / maxValue, 0), 1) : 0
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(label.uppercased())
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f %@", value, unit))
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(JarvisTheme.cyanAccent)
                }
                SegmentedMeterView(fraction: fraction, segments: 16)
            }

        case .keyValue(_, let key, let value):
            HStack {
                Text(key.uppercased())
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                Text(value)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.03), in: ChamferedRect(cut: 5))

        case .actionButton(_, let label, let symbol, let command):
            Button {
                harness.dispatchCommand(command)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(JarvisTheme.cyanAccent)
                    Text(label)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .jarvisGlass(in: ChamferedRect(cut: 6), interactive: true)

        case .divider:
            TickRulerView(tickCount: 15)
        }
    }
}

// MARK: - Shared Header Helper

@ViewBuilder
private func dynamicHeader(code: String, title: String, accent: Color) -> some View {
    HStack(spacing: 6) {
        Text(code)
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .foregroundStyle(accent)
        Text("// \(title)")
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .tracking(1.0)
            .foregroundStyle(.white.opacity(0.84))
            .lineLimit(1)
        Spacer(minLength: 24)
    }
}
