import SwiftUI

/// Root J.A.R.V.I.S. HUD surface.
/// Uses a SINGLE `GlassEffectContainer` (`JarvisGlassContainer`) across the compact
/// Command Pill and the dynamically mutating widget canvas to preserve 120Hz ProMotion performance.
struct HUDView: View {
    let windowManager: WindowManager
    let telemetry: SystemTelemetryMonitor
    @Bindable var harness: HarnessStore
    let layoutStore: HUDLayoutStore

    @Namespace private var hudNamespace

    var body: some View {
        JarvisGlassContainer(spacing: 14) {
            if windowManager.isExpanded {
                expandedDashboard
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
            } else {
                CommandPillView(
                    telemetry: telemetry,
                    harness: harness,
                    namespace: hudNamespace,
                    onExpand: {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                            windowManager.setExpanded(true)
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .preferredColorScheme(.dark)
        .environment(\.jarvisGlassAppearance, layoutStore.glassAppearance)
        .onChange(of: layoutStore.widgets) { _, _ in
            windowManager.syncExpandedSize(animated: true)
        }
        .onChange(of: layoutStore.glassAppearance) { _, _ in
            windowManager.syncGlassAppearance()
        }
    }

    private var expandedDashboard: some View {
        VStack(spacing: 12) {
            dashboardHeader

            if layoutStore.widgets.isEmpty {
                emptyCanvasView
            } else {
                GeometryReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(layoutStore.widgets) { widget in
                                DynamicWidgetView(
                                    widget: widget,
                                    telemetry: telemetry,
                                    harness: harness,
                                    layoutStore: layoutStore,
                                    namespace: hudNamespace
                                )
                                .frame(height: max(proxy.size.height, 260))
                                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                            }
                        }
                        .frame(minWidth: proxy.size.width, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jarvisGlass(in: ChamferedRect(cut: JarvisTheme.hudChamfer))
        .overlay(CornerBracketsOverlay(length: 12, isHovered: true))
        .jarvisGlassID("jarvis-hud-shell", in: hudNamespace)
    }

    private var dashboardHeader: some View {
        HStack(spacing: 12) {
            // Morphing Segmented Radial Voice Orb shared with CommandPillView
            Button {
                harness.toggleVoiceCapture()
            } label: {
                JarvisRadialCoreView(
                    size: 32,
                    isActive: harness.isVoiceListening
                )
            }
            .buttonStyle(.plain)
            .jarvisGlass(in: Circle(), interactive: true)
            .jarvisGlassID("voice-orb", in: hudNamespace)
            .help("Toggle Voice Link")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("J.A.R.V.I.S.")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .tracking(2.0)
                        .foregroundStyle(JarvisTheme.cyanAccent)

                    Text("// DYNAMIC HUD · \(layoutStore.widgets.count) PANELS")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Text(bridgeStatusSubtitle)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75))
            }

            Spacer(minLength: 8)

            // Fallback inline command bar when the user removes the LiveTranscript widget
            if !layoutStore.hasTranscriptWidget {
                HStack(spacing: 6) {
                    Text(">")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(JarvisTheme.cyanAccent)
                    TextField("add transcript · reset layout…", text: $harness.commandDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white)
                        .frame(width: 210)
                        .onSubmit { harness.submitDraft() }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.06), in: ChamferedRect(cut: 6))
                .overlay(
                    ChamferedRect(cut: 6)
                        .strokeBorder(JarvisTheme.cyanAccent.opacity(0.32), lineWidth: 1)
                )
            }

            HStack(spacing: 8) {
                statusBadge(
                    label: "CPU",
                    value: String(format: "%02.0f%%", telemetry.snapshot.cpuUsagePercent),
                    isWarning: telemetry.snapshot.cpuUsagePercent >= 80
                )
                statusBadge(
                    label: "MEM",
                    value: String(format: "%.1fG", telemetry.snapshot.memoryUsedGB),
                    isWarning: telemetry.snapshot.memoryUsageFraction >= 0.85
                )

                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                        windowManager.setExpanded(false)
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .jarvisGlass(in: ChamferedRect(cut: JarvisTheme.controlChamfer), interactive: true)
                .jarvisGlassID("hud-toggle", in: hudNamespace)
                .help("Collapse to Command Pill")
            }
        }
    }

    private var emptyCanvasView: some View {
        VStack(spacing: 10) {
            Text("NO ACTIVE PANELS")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .tracking(1.4)
                .foregroundStyle(JarvisTheme.cyanAccent)
            Text("Use the header command bar (`add metric GPU 64%`, `reset layout`) to build your HUD.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.72))
            Button("Restore Default Layout") {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                    _ = layoutStore.apply(.resetDefault)
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(JarvisTheme.cyanAccent)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .jarvisGlass(in: ChamferedRect(cut: 6), interactive: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var bridgeStatusSubtitle: String {
        let ipcState = harness.isSocketListening ? "IPC LIVE" : "IPC STANDBY"
        if harness.runningCommandCount > 0 {
            return "\(harness.runningCommandCount) RUNNING · \(ipcState) · \(harness.totalActiveAgents) AGENTS"
        }
        return "\(ipcState) · \(harness.totalActiveAgents) ACTIVE AGENTS · KIRO / KIRO-CREW"
    }

    private func statusBadge(label: String, value: String, isWarning: Bool) -> some View {
        let signalColor = isWarning ? JarvisTheme.amberWarning : JarvisTheme.cyanAccent

        return HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(signalColor)
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .jarvisGlass(in: ChamferedRect(cut: 6))
    }
}
