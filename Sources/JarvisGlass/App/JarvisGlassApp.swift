import AppKit
import SwiftUI

@main
struct JarvisGlassApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @State private var windowManager = WindowManager()
    @State private var telemetry = SystemTelemetryMonitor()
    @State private var layoutStore: HUDLayoutStore
    @State private var harness: HarnessStore

    init() {
        let store = HUDLayoutStore()
        _layoutStore = State(initialValue: store)
        _harness = State(initialValue: HarnessStore(layoutStore: store))
    }

    var body: some Scene {
        MenuBarExtra("J.A.R.V.I.S.", systemImage: "aqi.medium") {
            Button(windowManager.isVisible ? "Hide HUD" : "Show HUD") {
                windowManager.toggleVisibility()
            }
            .keyboardShortcut("h", modifiers: [.command, .shift])

            Button(windowManager.isExpanded ? "Collapse to Command Pill" : "Expand Dashboard") {
                windowManager.toggleExpanded()
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])

            Menu("Glass Surface") {
                ForEach(GlassAppearance.allCases, id: \.self) { mode in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            layoutStore.glassAppearance = mode
                        }
                    } label: {
                        if layoutStore.glassAppearance == mode {
                            Label(mode.label, systemImage: "checkmark")
                        } else {
                            Text(mode.label)
                        }
                    }
                }
            }

            Button("Refresh Workspaces") {
                harness.refreshWorkspaces()
            }

            Button("Reset HUD Layout") {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                    _ = layoutStore.apply(.resetDefault)
                }
            }

            Button("Center HUD at Bottom") {
                windowManager.repositionToBottomCenter(animated: true)
            }

            Divider()

            Button("Quit JarvisGlass") {
                harness.stopBridge()
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .onChange(of: appDelegate.didFinishLaunching, initial: true) { _, launched in
            guard launched else { return }
            telemetry.start()
            harness.startBridge()
            windowManager.setupIfNeeded(
                telemetry: telemetry,
                harness: harness,
                layoutStore: layoutStore
            )
        }
    }
}

@MainActor
@Observable
final class AppDelegate: NSObject, NSApplicationDelegate {
    var didFinishLaunching: Bool = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep the app as a lightweight floating HUD / menu-bar accessory.
        NSApplication.shared.setActivationPolicy(.accessory)
        didFinishLaunching = true
    }
}
