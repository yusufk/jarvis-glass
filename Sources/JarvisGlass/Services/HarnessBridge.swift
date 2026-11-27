import Darwin
import Foundation

/// Live event emitted by external harness processes (`kiro` / `kiro-crew`) or the local IPC socket.
enum HarnessBridgeEvent: Sendable {
    case stdoutLine(String)
    case stderrLine(String)
    case processExited(command: String, exitCode: Int32)
    case ipcDirective(String)
    case socketStatusChanged(listening: Bool, path: String)
}

/// Scans `~/Development` (or `JARVIS_PROJECTS_ROOT`) for real local projects and
/// detects `.git/HEAD` branches plus `.kiro` / `.kiro-crew` harness directories.
enum WorkspaceScanner {
    static func scanProjects() -> [HarnessProject] {
        let envRoot = ProcessInfo.processInfo.environment["JARVIS_PROJECTS_ROOT"]
        let rootURL: URL
        if let envRoot, !envRoot.isEmpty {
            rootURL = URL(fileURLWithPath: envRoot, isDirectory: true)
        } else {
            rootURL = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Development", isDirectory: true)
        }

        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var discovered: [(date: Date, project: HarnessProject)] = []

        for dir in entries {
            let values = try? dir.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
            guard values?.isDirectory == true else { continue }

            let hasGit = fm.fileExists(atPath: dir.appendingPathComponent(".git").path)
            let hasKiro = fm.fileExists(atPath: dir.appendingPathComponent(".kiro").path)
            let hasCrew = fm.fileExists(atPath: dir.appendingPathComponent(".kiro-crew").path)
            guard hasGit || hasKiro || hasCrew else { continue }

            let branch = readGitBranch(in: dir) ?? "detached"
            let engine: HarnessEngine = hasCrew ? .kiroCrew : .kiro
            let summary: String
            if hasCrew {
                summary = "kiro-crew workspace · \(dir.lastPathComponent)"
            } else if hasKiro {
                summary = "kiro spec workspace · \(dir.lastPathComponent)"
            } else {
                summary = "git workspace · ready for harness"
            }

            let project = HarnessProject(
                id: UUID(),
                name: dir.lastPathComponent,
                branch: branch,
                engine: engine,
                activeAgents: hasCrew ? 2 : (hasKiro ? 1 : 0),
                status: (hasKiro || hasCrew) ? .running : .idle,
                summary: summary,
                path: dir.path
            )
            discovered.append((values?.contentModificationDate ?? .distantPast, project))
        }

        return discovered
            .sorted { $0.date > $1.date }
            .prefix(8)
            .map(\.project)
    }

    private static func readGitBranch(in dir: URL) -> String? {
        let headURL = dir.appendingPathComponent(".git/HEAD")
        guard let raw = try? String(contentsOf: headURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines) else {
            return nil
        }
        if raw.hasPrefix("ref: refs/heads/") {
            return String(raw.dropFirst("ref: refs/heads/".count))
        }
        return String(raw.prefix(7))
    }
}

/// Runs `kiro`, `kiro-crew`, or shell commands asynchronously inside a workspace directory
/// and streams stdout/stderr line-by-line back to the HUD.
final class HarnessProcessRunner: Sendable {
    private static let searchPaths: [String] = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin",
        "/bin",
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path,
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cargo/bin").path,
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".kiro/bin").path
    ]

    /// Launches a command string via `/bin/zsh -lc` (preserving user toolchains on PATH)
    /// and yields live `HarnessBridgeEvent` lines.
    func run(
        command: String,
        workingDirectory: String?,
        onEvent: @escaping @Sendable (HarnessBridgeEvent) -> Void
    ) -> Task<Void, Never> {
        Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-c", command]

            var env = ProcessInfo.processInfo.environment
            let existingPath = env["PATH"] ?? "/usr/bin:/bin"
            env["PATH"] = (Self.searchPaths + [existingPath]).joined(separator: ":")
            env["JARVIS_HUD_SOCKET"] = HarnessSocketServer.defaultSocketPath
            env["JARVIS_SOURCE_ROOT"] = EmbeddedSessionContext.sourceRootURL.path
            env["JARVIS_CONTEXT_FILE"] = EmbeddedSessionContext.contextFileURL.path
            env["JARVIS_LAYOUT_FILE"] = EmbeddedSessionContext.layoutFileURL.path
            process.environment = env

            if let workingDirectory, FileManager.default.fileExists(atPath: workingDirectory) {
                process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)
            }

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            let stdoutTask = Task.detached {
                do {
                    for try await line in stdoutPipe.fileHandleForReading.bytes.lines {
                        onEvent(.stdoutLine(line))
                    }
                } catch {}
            }

            let stderrTask = Task.detached {
                do {
                    for try await line in stderrPipe.fileHandleForReading.bytes.lines {
                        onEvent(.stderrLine(line))
                    }
                } catch {}
            }

            do {
                try process.run()
                process.waitUntilExit()
                _ = await (stdoutTask.value, stderrTask.value)
                onEvent(.processExited(command: command, exitCode: process.terminationStatus))
            } catch {
                stdoutTask.cancel()
                stderrTask.cancel()
                onEvent(.stderrLine("Failed to launch process: \(error.localizedDescription)"))
                onEvent(.processExited(command: command, exitCode: -1))
            }
        }
    }
}

/// Lightweight local Unix domain socket server (`/tmp/jarvis-glass.sock`) so external
/// `kiro`, `kiro-crew`, or CLI scripts can stream live `HUDMutation` JSON or natural-language
/// directives into the HUD with `nc -U /tmp/jarvis-glass.sock`.
final class HarnessSocketServer: @unchecked Sendable {
    static let defaultSocketPath = "/tmp/jarvis-glass.sock"

    let socketPath: String
    private var listenFD: Int32 = -1
    private var acceptTask: Task<Void, Never>?

    init(socketPath: String = HarnessSocketServer.defaultSocketPath) {
        self.socketPath = socketPath
    }

    func start(onEvent: @escaping @Sendable (HarnessBridgeEvent) -> Void) {
        guard acceptTask == nil else { return }
        let path = socketPath

        acceptTask = Task.detached(priority: .utility) { [weak self] in
            unlink(path)
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            guard fd >= 0 else {
                onEvent(.socketStatusChanged(listening: false, path: path))
                return
            }

            var addr = sockaddr_un()
            addr.sun_family = sa_family_t(AF_UNIX)
            let pathBytes = Array(path.utf8CString)
            let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
            guard pathBytes.count <= maxLen else {
                close(fd)
                onEvent(.socketStatusChanged(listening: false, path: path))
                return
            }

            withUnsafeMutablePointer(to: &addr.sun_path) { sunPathPtr in
                sunPathPtr.withMemoryRebound(to: CChar.self, capacity: maxLen) { cstr in
                    for i in 0..<pathBytes.count {
                        cstr[i] = pathBytes[i]
                    }
                }
            }

            let bindResult = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }

            guard bindResult == 0, Darwin.listen(fd, 16) == 0 else {
                close(fd)
                onEvent(.socketStatusChanged(listening: false, path: path))
                return
            }

            self?.listenFD = fd
            onEvent(.socketStatusChanged(listening: true, path: path))

            while !Task.isCancelled {
                let clientFD = Darwin.accept(fd, nil, nil)
                if clientFD < 0 {
                    if errno == EINTR { continue }
                    break
                }

                // Read all newline-delimited directives from this client connection
                var buffer = [UInt8](repeating: 0, count: 4096)
                var accumulated = Data()
                while true {
                    let bytesRead = Darwin.read(clientFD, &buffer, buffer.count)
                    if bytesRead <= 0 { break }
                    accumulated.append(buffer, count: bytesRead)
                }
                close(clientFD)

                if let text = String(data: accumulated, encoding: .utf8) {
                    for line in text.split(whereSeparator: \.isNewline) {
                        let cleaned = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty {
                            onEvent(.ipcDirective(cleaned))
                        }
                    }
                }
            }

            close(fd)
            unlink(path)
            onEvent(.socketStatusChanged(listening: false, path: path))
        }
    }

    func stop() {
        acceptTask?.cancel()
        acceptTask = nil
        if listenFD >= 0 {
            close(listenFD)
            listenFD = -1
        }
        unlink(socketPath)
    }
}
