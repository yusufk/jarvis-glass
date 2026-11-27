import SwiftUI

/// Card 3 (TRN.03): Live Transcript / Assistant & AI Harness (`kiro` / `kiro-crew`) Feed.
struct LiveTranscriptCard: View {
    @Bindable var harness: HarnessStore
    var code: String = "TRN.03"
    var title: String = "LIVE TRANSCRIPT"
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(code)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(JarvisTheme.cyanAccent)
                Text("// \(title)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .tracking(1.0)
                    .foregroundStyle(.white.opacity(0.82))
                Spacer()
                Text(harness.isVoiceListening ? "MIC LIVE" : "STANDBY")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(harness.isVoiceListening ? JarvisTheme.cyanAccent : .secondary)
            }

            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(harness.transcript) { entry in
                            transcriptRow(entry)
                                .id(entry.id)
                        }
                    }
                    .padding(.trailing, 4)
                }
                .onChange(of: harness.transcript.count) { _, _ in
                    if let lastID = harness.transcript.last?.id {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }

            // Direct harness command bar
            HStack(spacing: 8) {
                Text(">")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(JarvisTheme.cyanAccent)

                TextField("Dispatch kiro or kiro-crew command…", text: $harness.commandDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white)
                    .onSubmit {
                        harness.submitDraft()
                    }

                Button {
                    harness.submitDraft()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(JarvisTheme.cyanAccent)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .jarvisGlass(in: ChamferedRect(cut: 5), interactive: true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.05), in: ChamferedRect(cut: 7))
            .overlay(
                ChamferedRect(cut: 7)
                    .strokeBorder(JarvisTheme.cyanAccent.opacity(0.28), lineWidth: 1)
            )
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .jarvisGlass(in: ChamferedRect(cut: JarvisTheme.cardChamfer))
        .overlay(CornerBracketsOverlay(length: 9, isHovered: isHovered))
        .onHover { isHovered = $0 }
    }

    private func transcriptRow(_ entry: TranscriptEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(entry.speaker.rawValue)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(speakerColor(entry.speaker))

                if let tag = entry.tag {
                    Text(tag)
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(JarvisTheme.cyanAccent.opacity(0.9))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .overlay(
                            ChamferedRect(cut: 3)
                                .strokeBorder(JarvisTheme.cyanAccent.opacity(0.32), lineWidth: 1)
                        )
                }

                Spacer()

                Text(entry.timestamp, format: .dateTime.hour().minute().second())
                    .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Text(entry.message)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.90))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.03), in: ChamferedRect(cut: 6))
        .overlay(
            ChamferedRect(cut: 6)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
        )
    }

    /// Single-hue discipline: cyan for J.A.R.V.I.S./harness, crisp white for user.
    private func speakerColor(_ speaker: TranscriptEntry.Speaker) -> Color {
        switch speaker {
        case .user: return .white
        case .jarvis: return JarvisTheme.cyanAccent
        case .harness: return JarvisTheme.cyanAccent.opacity(0.85)
        }
    }
}
