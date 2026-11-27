import SwiftUI

/// Compact bottom-center Command Pill / Voice Orb featuring the calm rotating
/// segmented radial instrument. Morphs into the full chamfered HUD dashboard.
struct CommandPillView: View {
    let telemetry: SystemTelemetryMonitor
    let harness: HarnessStore
    let namespace: Namespace.ID
    let onExpand: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 12) {
            // Interactive Segmented Radial Voice Orb
            Button {
                harness.toggleVoiceCapture()
            } label: {
                JarvisRadialCoreView(
                    size: 38,
                    isActive: harness.isVoiceListening
                )
            }
            .buttonStyle(.plain)
            .jarvisGlass(in: Circle(), interactive: true)
            .jarvisGlassID("voice-orb", in: namespace)
            .help("Toggle Voice Link")

            // Compact coded readout
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text((harness.selectedProject?.name ?? "jarvis-glass").uppercased())
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(harness.selectedProject?.engine.rawValue ?? "kiro-crew")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(JarvisTheme.cyanAccent)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .overlay(
                            ChamferedRect(cut: 3)
                                .strokeBorder(JarvisTheme.cyanAccent.opacity(0.45), lineWidth: 1)
                        )
                }

                HStack(spacing: 8) {
                    Text(String(format: "CPU %02.0f%%", telemetry.snapshot.cpuUsagePercent))
                    Text("│")
                        .foregroundStyle(JarvisTheme.cyanAccent.opacity(0.35))
                    Text(String(format: "RAM %.1fG", telemetry.snapshot.memoryUsedGB))
                    Text("│")
                        .foregroundStyle(JarvisTheme.cyanAccent.opacity(0.35))
                    Text("\(harness.totalActiveAgents) AGENTS")
                        .foregroundStyle(JarvisTheme.cyanAccent)
                }
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.78))
            }

            Spacer(minLength: 4)

            // Expand button
            Button(action: onExpand) {
                HStack(spacing: 5) {
                    Text("HUD")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(1)
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .jarvisGlass(in: ChamferedRect(cut: JarvisTheme.controlChamfer), interactive: true)
            .jarvisGlassID("hud-toggle", in: namespace)
            .help("Expand Dashboard")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .jarvisGlass(in: ChamferedRect(cut: 16), interactive: true)
        .overlay(CornerBracketsOverlay(length: 8, isHovered: isHovered))
        .jarvisGlassID("jarvis-hud-shell", in: namespace)
        .onHover { isHovered = $0 }
    }
}
