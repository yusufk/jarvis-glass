import AppKit
import Darwin
import Foundation

/// Assembles full source-code and live HUD state context for the embedded AI session,
/// persists/watches `~/.jarvis-glass/hud-layout.json` for zero-restart edits, and
/// supports seamless `swift build` + hot-relaunch when Swift source files are modified.
enum EmbeddedSessionContext {
    static var stateDirectory: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".jarvis-glass", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var layoutFileURL: URL {
        stateDirectory.appendingPathComponent("hud-layout.json")
    }

    static var contextFileURL: URL {
        stateDirectory.appendingPathComponent("session-context.md")
    }

    /// Resolves the `JarvisGlass` Swift package root so the embedded session always
    /// has direct access to its own source code.
    static var sourceRootURL: URL {
        if let env = ProcessInfo.processInfo.environment["JARVIS_SOURCE_ROOT"],
           !env.isEmpty,
           FileManager.default.fileExists(atPath: env) {
            return URL(fileURLWithPath: env, isDirectory: true)
        }

        // Walk upward from current working directory or bundle/executable path to find Package.swift
        let candidates: [URL] = [
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true),
            Bundle.main.bundleURL,
            URL(fileURLWithPath: CommandLine.arguments.first ?? "", isDirectory: false).deletingLastPathComponent()
        ]

        for start in candidates {
            var cursor = start
            for _ in 0..<8 {
                let pkg = cursor.appendingPathComponent("Package.swift")
                if FileManager.default.fileExists(atPath: pkg.path) {
                    return cursor
                }
                let parent = cursor.deletingLastPathComponent()
                if parent.path == cursor.path { break }
                cursor = parent
            }
        }

        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Development/jarvis-glass", isDirectory: true)
    }

    /// Lists all Swift source files under `Sources/JarvisGlass` with line counts.
    static func listSourceFiles(in root: URL = sourceRootURL) -> [(relativePath: String, lines: Int)] {
        let sourcesDir = root.appendingPathComponent("Sources", isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(
            at: sourcesDir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var results: [(String, Int)] = []
        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension == "swift" else { continue }
            let rel = fileURL.path.replacingOccurrences(of: root.path + "/", with: "")
            let lineCount = (try? String(contentsOf: fileURL, encoding: .utf8)
                .components(separatedBy: .newlines).count) ?? 0
            results.append((rel, lineCount))
        }
        return results.sorted { $0.0 < $1.0 }
    }

    /// Writes a fresh markdown context pack (`~/.jarvis-glass/session-context.md`) containing:
    /// 1. Full `JarvisGlass` source tree and key schema files
    /// 2. Live mounted `HUDWidget` JSON
    /// 3. Zero-restart UI mutation instructions (stdout `JARVIS_HUD:`, Unix socket, or `hud-layout.json`)
    /// 4. Source self-modification + hot-reload instructions
    @discardableResult
    static func writeContextSnapshot(
        widgets: [HUDWidget],
        selectedProject: HarnessProject?
    ) -> URL {
        let root = sourceRootURL
        let files = listSourceFiles(in: root)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let layoutJSON = (try? String(data: encoder.encode(widgets), encoding: .utf8)) ?? "[]"

        let modelSchemaPath = root.appendingPathComponent("Sources/JarvisGlass/Models/HUDWidgetModels.swift")
        let modelSchema = (try? String(contentsOf: modelSchemaPath, encoding: .utf8)) ?? "(HUDWidgetModels.swift unavailable)"

        let fileIndex = files.map { "- `\($0.relativePath)` (\($0.lines) lines)" }.joined(separator: "\n")

        let markdown = """
        # JarvisGlass Embedded Session Context

        You are operating inside the live **JarvisGlass** native macOS 26 Liquid Glass HUD.

        ## Environment Paths
        - **Source Root (`JARVIS_SOURCE_ROOT`)**: `\(root.path)`
        - **Live Layout File (`JARVIS_LAYOUT_FILE`)**: `\(layoutFileURL.path)` (file-watched — edits apply **instantly without restart**)
        - **Live IPC Socket (`JARVIS_HUD_SOCKET`)**: `\(HarnessSocketServer.defaultSocketPath)`
        - **Active Workspace**: `\(selectedProject?.name ?? "jarvis-glass")` (`\(selectedProject?.path ?? root.path)`)

        ## Zero-Restart On-The-Fly UI Updates (Preferred)
        You can add, modify, resize, or remove panels **without restarting** the app in three ways:
        1. **Print to stdout**: `JARVIS_HUD: <HUDMutation JSON or natural-language directive>`
        2. **Write to Unix socket**: `echo 'add metric GPU 72%' | nc -U \(HarnessSocketServer.defaultSocketPath)`
        3. **Edit `\(layoutFileURL.path)` directly**: save valid `[HUDWidget]` JSON — the HUD hot-reloads immediately.

        Use `HUDWidgetKind.customPanel(CustomPanelPayload(blocks: [...]))` to compose custom native panels with text, segmented metric meters, key-value rows, dividers, and interactive `actionButton` controls.

        ## Source Self-Modification + Hot-Reload
        If a requested visual feature requires editing Swift source code in `\(root.path)`, edit the files directly and trigger `JARVIS_HUD: rebuild` (or run `rebuild` in chat). JarvisGlass will compile with `swift build`, preserve `hud-layout.json`, and seamlessly relaunch the updated binary.

        ## Source Tree (`\(root.path)`)
        \(fileIndex)

        ## Live Mounted Widgets (`hud-layout.json`)
        ```json
        \(layoutJSON)
        ```

        ## Widget & Mutation Schema (`HUDWidgetModels.swift`)
        ```swift
        \(modelSchema)
        ```
        """

        try? markdown.write(to: contextFileURL, atomically: true, encoding: .utf8)
        return contextFileURL
    }
}

/// Watches `~/.jarvis-glass/hud-layout.json` via `DispatchSource` so any external
/// edit by an embedded AI session hot-reloads the HUD layout with zero restart.
final class LayoutFileWatcher: @unchecked Sendable {
    private var source: DispatchSourceFileSystemObject?
    private var fileDescriptor: Int32 = -1
    private let queue = DispatchQueue(label: "com.jarvisglass.layout-watcher", qos: .utility)

    func start(watching url: URL, onChange: @escaping @Sendable () -> Void) {
        stop()

        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: Data("[]".utf8))
        }

        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        fileDescriptor = fd

        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .extend, .attrib],
            queue: queue
        )

        src.setEventHandler { [weak self] in
            let flags = src.data
            onChange()
            if flags.contains(.rename) {
                // Atomic writes replace the inode; re-attach cleanly.
                self?.start(watching: url, onChange: onChange)
            }
        }

        src.setCancelHandler { [fd] in
            close(fd)
        }

        source = src
        src.resume()
    }

    func stop() {
        source?.cancel()
        source = nil
        fileDescriptor = -1
    }
}

/// Rebuilds the `JarvisGlass` Swift package in the background after source edits and
/// seamlessly launches the updated executable before terminating the old instance.
enum SelfReloadController {
    static func rebuildAndRelaunch(
        sourceRoot: URL = EmbeddedSessionContext.sourceRootURL,
        onLog: @escaping @Sendable (String) -> Void,
        onReadyToTerminate: @escaping @Sendable () -> Void
    ) {
        Task.detached(priority: .userInitiated) {
            onLog("Building updated JarvisGlass binary in \(sourceRoot.path)…")

            let buildProcess = Process()
            buildProcess.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
            buildProcess.arguments = ["build"]
            buildProcess.currentDirectoryURL = sourceRoot

            let pipe = Pipe()
            buildProcess.standardOutput = pipe
            buildProcess.standardError = pipe

            do {
                try buildProcess.run()
                buildProcess.waitUntilExit()
                let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                if buildProcess.terminationStatus != 0 {
                    let tail = output.split(whereSeparator: \.isNewline).suffix(4).joined(separator: " | ")
                    onLog("Hot-reload build failed (\(buildProcess.terminationStatus)): \(tail)")
                    return
                }
            } catch {
                onLog("Hot-reload failed to start swift build: \(error.localizedDescription)")
                return
            }

            let binaryURL = sourceRoot.appendingPathComponent(".build/debug/JarvisGlass")
            guard FileManager.default.isExecutableFile(atPath: binaryURL.path) else {
                onLog("Build succeeded, but executable not found at \(binaryURL.path).")
                return
            }

            onLog("Build succeeded. Hot-swapping JarvisGlass instance…")
            let relaunch = Process()
            relaunch.executableURL = binaryURL
            relaunch.currentDirectoryURL = sourceRoot
            do {
                try relaunch.run()
                onReadyToTerminate()
            } catch {
                onLog("Failed to launch updated binary: \(error.localizedDescription)")
            }
        }
    }
}
