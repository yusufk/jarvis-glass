import SwiftUI

/// Card 2 (CTX.02): Active Context & Quick Actions for `kiro` and `kiro-crew` workspaces.
struct ActiveContextCard: View {
    let harness: HarnessStore
    var code: String = "CTX.02"
    var title: String = "HARNESS OPS"
    @State private var isHovered = false
    @State private var hoveredActionID: UUID?

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                Text(code)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(JarvisTheme.cyanAccent)
                Text("// \(title)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .tracking(1.0)
                    .foregroundStyle(.white.opacity(0.82))
                Spacer()
                Text("\(harness.projects.count) WORKSPACES")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(JarvisTheme.cyanAccent)
            }

            // Active kiro / kiro-crew workspaces (scrollable when many repos exist)
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 6) {
                    ForEach(harness.projects) { project in
                        projectRow(project)
                    }
                }
                .padding(.trailing, 4)
            }
            .frame(maxHeight: .infinity)

            TickRulerView(tickCount: 25)

            // Quick Actions grid pinned at bottom with hover-snapping corner brackets
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(harness.quickActions) { action in
                    let tileHovered = hoveredActionID == action.id
                    Button {
                        harness.executeQuickAction(action)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: action.symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(JarvisTheme.cyanAccent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(action.title)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(action.subtitle)
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .jarvisGlass(
                        in: ChamferedRect(cut: JarvisTheme.controlChamfer),
                        interactive: true
                    )
                    .overlay(CornerBracketsOverlay(length: 6, isHovered: tileHovered))
                    .onHover { hovering in
                        hoveredActionID = hovering ? action.id : nil
                    }
                }
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        .jarvisGlass(in: ChamferedRect(cut: JarvisTheme.cardChamfer))
        .overlay(CornerBracketsOverlay(length: 9, isHovered: isHovered))
        .onHover { isHovered = $0 }
    }

    private func projectRow(_ project: HarnessProject) -> some View {
        let isSelected = harness.selectedProject?.id == project.id
        let statusColor: Color = project.status == .warning
            ? JarvisTheme.amberWarning
            : JarvisTheme.cyanAccent

        return Button {
            harness.selectedProjectID = project.id
        } label: {
            HStack(spacing: 8) {
                Image(systemName: project.engine.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSelected ? statusColor : .white.opacity(0.65))
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(project.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(project.branch)
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Text(project.summary)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.70))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Text("\(project.activeAgents)")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(statusColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .overlay(
                        ChamferedRect(cut: 3)
                            .strokeBorder(statusColor.opacity(0.55), lineWidth: 1)
                    )
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                isSelected ? JarvisTheme.cyanAccent.opacity(0.12) : Color.white.opacity(0.03),
                in: ChamferedRect(cut: 6)
            )
            .overlay(
                ChamferedRect(cut: 6)
                    .strokeBorder(
                        isSelected ? statusColor.opacity(0.55) : Color.white.opacity(0.08),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
    }
}
