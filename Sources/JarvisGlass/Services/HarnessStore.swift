import AppKit
import Foundation
import Observation
import SwiftUI

/// Central state coordinator for AI harness frameworks (`kiro` and `kiro-crew`),
/// live workspace discovery, subprocess streaming, Unix socket IPC, and chat-driven HUD mutations.
@MainActor
@Observable
final class HarnessStore {
    let layoutStore: HUDLayoutStore

    private let processRunner = HarnessProcessRunner()
    private let socketServer = HarnessSocketServer()
    private let layoutWatcher = LayoutFileWatcher()
    private var activeTasks: [UUID: Task<Void, Never>] = [:]

    private(set) var isSocketListening: Bool = false
    private(set) var socketPath: String = HarnessSocketServer.defaultSocketPath
    private(set) var runningCommandCount: Int = 0

    var projects: [HarnessProject] = [
        HarnessProject(
            id: UUID(),
            name: "jarvis-glass",
            branch: "main",
            engine: .kiroCrew,
            activeAgents: 3,
            status: .running,
            summary: "Dynamic Liquid Glass HUD + A2UI widget graph"
        ),
        HarnessProject(
            id: UUID(),
            name: "atlas-runtime",
            branch: "feat/ipc-bridge",
            engine: .kiro,
            activeAgents: 1,
            status: .running,
            summary: "Streaming JSON-RPC harness bridge"
        ),
        HarnessProject(
            id: UUID(),
            name: "orbital-evals",
            branch: "eval/v2.4",
            engine: .kiroCrew,
            activeAgents: 2,
            status: .queued,
            summary: "Awaiting benchmark runner slot"
        )
    ]

    var selectedProjectID: UUID?
    var isVoiceListening: Bool = false
    var commandDraft: String = ""

    let quickActions: [QuickActionItem] = [
        QuickActionItem(
            id: UUID(),
            title: "Add Metric",
            subtitle: "GPU 64%",
            symbol: "gauge.with.needle",
            command: "add metric GPU Load 64%"
        ),
        QuickActionItem(
            id: UUID(),
            title: "Add Checklist",
            subtitle: "Deploy tasks",
            symbol: "checklist",
            command: "add checklist Deploy: build, verify, ship"
        ),
        QuickActionItem(
            id: UUID(),
            title: "Git Status",
            subtitle: "live workspace",
            symbol: "terminal",
            command: "git status -sb"
        ),
        QuickActionItem(
            id: UUID(),
            title: "Reset HUD",
            subtitle: "3-card default",
            symbol: "arrow.counterclockwise",
            command: "reset layout"
        )
    ]

    var transcript: [TranscriptEntry] = [
        TranscriptEntry(
            id: UUID(),
            timestamp: .now.addingTimeInterval(-30),
            speaker: .jarvis,
            message: "Dynamic HUD engine online. IPC socket ready at /tmp/jarvis-glass.sock.",
            tag: "SYSTEM"
        ),
        TranscriptEntry(
            id: UUID(),
            timestamp: .now.addingTimeInterval(-10),
            speaker: .jarvis,
            message: "Type HUD directives (`add metric GPU 64%`, `remove telemetry`) or run live CLI/harness commands (`kiro`, `kiro-crew`, `git status -sb`).",
            tag: "READY"
        )
    ]

    init(layoutStore: HUDLayoutStore = HUDLayoutStore()) {
        self.layoutStore = layoutStore
        self.selectedProjectID = projects.first?.id
    }

    var selectedProject: HarnessProject? {
        projects.first { $0.id == selectedProjectID } ?? projects.first
    }

    var totalActiveAgents: Int {
        projects.reduce(0) { $0 + $1.activeAgents }
    }

    // MARK: - Bridge Lifecycle

    func startBridge() {
        refreshWorkspaces()
        syncEmbeddedSessionContext()

        layoutWatcher.start(watching: EmbeddedSessionContext.layoutFileURL) { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                var changed = false
                withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                    changed = self.layoutStore.reloadFromDisk()
                }
                if changed {
                    self.syncEmbeddedSessionContext()
                    self.append(
                        speaker: .jarvis,
                        message: "Hot-reloaded HUD layout from hud-layout.json (\(self.layoutStore.widgets.count) panels).",
                        tag: "HOT-UI"
                    )
                }
            }
        }

        socketServer.start { [weak self] event in
            Task { @MainActor in
                self?.handleBridgeEvent(event)
            }
        }
    }

    func stopBridge() {
        layoutWatcher.stop()
        socketServer.stop()
        for task in activeTasks.values {
            task.cancel()
        }
        activeTasks.removeAll()
        runningCommandCount = 0
    }

    func syncEmbeddedSessionContext() {
        EmbeddedSessionContext.writeContextSnapshot(
            widgets: layoutStore.widgets,
            selectedProject: selectedProject
        )
    }

    func triggerSourceHotReload() {
        layoutStore.persistLayoutToDisk()
        syncEmbeddedSessionContext()
        SelfReloadController.rebuildAndRelaunch(
            onLog: { [weak self] message in
                Task { @MainActor in
                    self?.append(speaker: .jarvis, message: message, tag: "RELOAD")
                }
            },
            onReadyToTerminate: { [weak self] in
                Task { @MainActor in
                    self?.stopBridge()
                    NSApplication.shared.terminate(nil)
                }
            }
        )
    }

    func refreshWorkspaces() {
        let scanned = WorkspaceScanner.scanProjects()
        guard !scanned.isEmpty else { return }
        projects = scanned
        if selectedProjectID == nil || !projects.contains(where: { $0.id == selectedProjectID }) {
            selectedProjectID = projects.first?.id
        }
    }

    // MARK: - Interactions & Command Execution

    func toggleVoiceCapture() {
        isVoiceListening.toggle()
        append(
            speaker: .jarvis,
            message: isVoiceListening
                ? "Voice link armed. Listening for HUD or kiro-crew directive…"
                : "Voice link standby.",
            tag: "VOICE"
        )
    }

    func executeQuickAction(_ action: QuickActionItem) {
        dispatchCommand(action.command)
    }

    func submitDraft() {
        let trimmed = commandDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        commandDraft = ""
        dispatchCommand(trimmed)
    }

    func dispatchCommand(_ command: String) {
        append(speaker: .user, message: command, tag: selectedProject?.engine.rawValue)

        let lower = command.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // 0. Embedded session context & source self-reload commands
        if lower == "context" || lower == "session context" {
            syncEmbeddedSessionContext()
            let files = EmbeddedSessionContext.listSourceFiles()
            append(
                speaker: .jarvis,
                message: "Context synced (\(files.count) Swift files + \(layoutStore.widgets.count) live widgets) -> \(EmbeddedSessionContext.contextFileURL.path)",
                tag: "CTX"
            )
            return
        }

        if lower == "rebuild" || lower == "reload" || lower == "hot reload" {
            triggerSourceHotReload()
            return
        }

        // 1. Check if this command mutates the live HUD layout (zero-restart)
        if applyPotentialHUDDirective(command, sourceTag: "HUD-UI") {
            return
        }

        // 2. Refresh embedded session context before launching CLI / kiro / kiro-crew
        syncEmbeddedSessionContext()

        let effectiveCommand: String
        if lower.hasPrefix("ask ") || lower.hasPrefix("session ") {
            let prompt = command.split(separator: " ", maxSplits: 1).dropFirst().joined()
            let template = ProcessInfo.processInfo.environment["JARVIS_SESSION_CMD"]
                ?? "kiro chat --context \"$JARVIS_CONTEXT_FILE\""
            let escaped = prompt.replacingOccurrences(of: "\"", with: "\\\"")
            effectiveCommand = "\(template) \"\(escaped)\""
        } else {
            effectiveCommand = command
        }

        let taskID = UUID()
        runningCommandCount += 1
        let cwd = selectedProject?.path ?? EmbeddedSessionContext.sourceRootURL.path

        let task = processRunner.run(command: effectiveCommand, workingDirectory: cwd) { [weak self] event in
            Task { @MainActor in
                self?.handleBridgeEvent(event, taskID: taskID)
            }
        }
        activeTasks[taskID] = task
    }

    // MARK: - Event Handling

    private func handleBridgeEvent(_ event: HarnessBridgeEvent, taskID: UUID? = nil) {
        switch event {
        case .socketStatusChanged(let listening, let path):
            isSocketListening = listening
            socketPath = path

        case .ipcDirective(let line):
            let stripped = stripHUDPrefix(line)
            if stripped.lowercased() == "rebuild" || stripped.lowercased() == "reload" {
                triggerSourceHotReload()
                return
            }
            if !applyPotentialHUDDirective(stripped, sourceTag: "IPC") {
                append(speaker: .harness, message: line, tag: "IPC")
            }

        case .stdoutLine(let line):
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if trimmed.hasPrefix("JARVIS_HUD:") || trimmed.hasPrefix("{") {
                let payload = stripHUDPrefix(trimmed)
                if payload.lowercased() == "rebuild" || payload.lowercased() == "reload" {
                    triggerSourceHotReload()
                    return
                }
                if applyPotentialHUDDirective(payload, sourceTag: "AGENT-UI") {
                    return
                }
            }
            append(speaker: .harness, message: trimmed, tag: "OUT")

        case .stderrLine(let line):
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            append(speaker: .harness, message: trimmed, tag: "ERR")

        case .processExited(_, let exitCode):
            if let taskID {
                activeTasks.removeValue(forKey: taskID)
                runningCommandCount = max(runningCommandCount - 1, 0)
            }
            if exitCode != 0 {
                append(speaker: .jarvis, message: "Process exited with code \(exitCode).", tag: "EXIT")
            }
        }
    }

    @discardableResult
    private func applyPotentialHUDDirective(_ input: String, sourceTag: String) -> Bool {
        var uiFeedback: String?
        withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
            uiFeedback = layoutStore.handleChatDirective(input)
        }
        if let uiFeedback {
            syncEmbeddedSessionContext()
            append(speaker: .jarvis, message: uiFeedback, tag: sourceTag)
            return true
        }
        return false
    }

    private func stripHUDPrefix(_ line: String) -> String {
        if line.hasPrefix("JARVIS_HUD:") {
            return String(line.dropFirst("JARVIS_HUD:".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return line
    }

    private func append(speaker: TranscriptEntry.Speaker, message: String, tag: String?) {
        transcript.append(
            TranscriptEntry(
                id: UUID(),
                timestamp: .now,
                speaker: speaker,
                message: message,
                tag: tag
            )
        )
        if transcript.count > 60 {
            transcript.removeFirst(transcript.count - 60)
        }
    }
}
