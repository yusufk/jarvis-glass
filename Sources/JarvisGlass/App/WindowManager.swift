import AppKit
import Observation
import SwiftUI

/// Hosting view that accepts first-mouse clicks so buttons in the non-activating
/// floating HUD respond immediately without needing a prior focus click.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Borderless, transparent floating NSPanel configured as a macOS HUD overlay.
final class HUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // Keep false so SwiftUI buttons & TextFields inside the floating panel
        // never have their clicks swallowed by window-background dragging.
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
    }
}

/// Manages the lifecycle, dynamic screen anchoring, and macOS 26 `NSGlassEffectView` backing
/// for the floating J.A.R.V.I.S. HUD window.
@MainActor
@Observable
final class WindowManager {
    private(set) var isExpanded: Bool = false
    private(set) var isVisible: Bool = true

    private var panel: HUDPanel?
    private var hostingView: NSHostingView<AnyView>?
    private var backdropEffectView: NSView?
    private var glassContainerView: NSView?
    private var layoutStore: HUDLayoutStore?
    private var accessibilityObserver: NSObjectProtocol?

    private let compactSize = NSSize(width: 440, height: 86)
    private let expandedHeight: CGFloat = 440
    private let bottomScreenMargin: CGFloat = 26

    func setupIfNeeded(
        telemetry: SystemTelemetryMonitor,
        harness: HarnessStore,
        layoutStore: HUDLayoutStore
    ) {
        guard panel == nil else { return }
        self.layoutStore = layoutStore

        let initialFrame = anchoredFrame(for: compactSize)
        let hudPanel = HUDPanel(contentRect: initialFrame)

        let rootView = AnyView(
            HUDView(
                windowManager: self,
                telemetry: telemetry,
                harness: harness,
                layoutStore: layoutStore
            )
        )

        let host = FirstMouseHostingView(rootView: rootView)
        host.translatesAutoresizingMaskIntoConstraints = false
        host.sizingOptions = []

        let backing = makeBackingView(hosting: host)
        hudPanel.contentView = backing
        hudPanel.orderFrontRegardless()

        self.panel = hudPanel
        self.hostingView = host
        self.glassContainerView = backing

        accessibilityObserver = NotificationCenter.default.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshBackingForAccessibility()
            }
        }
    }

    func toggleExpanded() {
        setExpanded(!isExpanded)
    }

    func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        isExpanded = expanded
        updatePanelFrame(animated: true)
    }

    func syncExpandedSize(animated: Bool = true) {
        guard isExpanded else { return }
        updatePanelFrame(animated: animated)
    }

    func syncGlassAppearance() {
        let appearance = layoutStore?.glassAppearance ?? .pane
        if #available(macOS 26, *), let glassView = backdropEffectView as? NSGlassEffectView {
            glassView.tintColor = NSColor.systemCyan.withAlphaComponent(appearance == .pane ? 0.03 : 0.09)
        } else if let backdrop = backdropEffectView {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                backdrop.animator().alphaValue = appearance.backdropAlpha
            }
        }
    }

    func toggleVisibility() {
        guard let panel else { return }
        if panel.isVisible {
            panel.orderOut(nil)
            isVisible = false
        } else {
            repositionToBottomCenter(animated: false)
            panel.orderFrontRegardless()
            isVisible = true
        }
    }

    func repositionToBottomCenter(animated: Bool = true) {
        updatePanelFrame(animated: animated)
    }

    // MARK: - Private Backing & Geometry

    private func makeBackingView(hosting host: NSView) -> NSView {
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let appearance = layoutStore?.glassAppearance ?? .pane
        let cornerRadius = isExpanded ? JarvisTheme.hudCornerRadius : 22

        if reduceTransparency {
            let slateView = NSView()
            slateView.wantsLayer = true
            slateView.layer?.backgroundColor = NSColor(
                calibratedRed: 0.04,
                green: 0.06,
                blue: 0.09,
                alpha: 0.96
            ).cgColor
            slateView.layer?.cornerRadius = cornerRadius
            slateView.layer?.masksToBounds = true
            embed(host, in: slateView)
            backdropEffectView = nil
            return slateView
        }

        if #available(macOS 26, *) {
            let glassView = NSGlassEffectView()
            glassView.cornerRadius = cornerRadius
            glassView.tintColor = NSColor.systemCyan.withAlphaComponent(appearance == .pane ? 0.03 : 0.09)
            glassView.contentView = host
            backdropEffectView = glassView
            return glassView
        } else {
            // Keep the blur backdrop as a sibling behind NSHostingView so lowering
            // backdrop alpha creates an ultra-translucent glass pane while keeping
            // all foreground cyan HUD typography and 1px hairlines 100% crisp.
            let container = NSView()
            container.wantsLayer = true
            container.layer?.backgroundColor = NSColor.clear.cgColor
            container.layer?.cornerRadius = cornerRadius
            container.layer?.masksToBounds = true

            let visualEffect = NSVisualEffectView()
            visualEffect.translatesAutoresizingMaskIntoConstraints = false
            visualEffect.material = .hudWindow
            visualEffect.blendingMode = .behindWindow
            visualEffect.state = .active
            visualEffect.alphaValue = appearance.backdropAlpha

            embed(visualEffect, in: container)
            embed(host, in: container)
            backdropEffectView = visualEffect
            return container
        }
    }

    private func refreshBackingForAccessibility() {
        guard let panel, let host = hostingView else { return }
        host.removeFromSuperview()
        let updatedBacking = makeBackingView(hosting: host)
        panel.contentView = updatedBacking
        glassContainerView = updatedBacking
    }

    private func updatePanelFrame(animated: Bool) {
        guard let panel else { return }
        let screenFrame = currentScreenVisibleFrame()
        let maxAllowedWidth = max(screenFrame.width - 48, 480)
        let dynamicWidth = min(layoutStore?.preferredExpandedWidth ?? 990, maxAllowedWidth)
        let targetSize = isExpanded
            ? NSSize(width: dynamicWidth, height: expandedHeight)
            : compactSize
        let targetFrame = anchoredFrame(for: targetSize)
        let targetRadius: CGFloat = isExpanded ? JarvisTheme.hudCornerRadius : 22

        if #available(macOS 26, *), let glassView = backdropEffectView as? NSGlassEffectView {
            glassView.cornerRadius = targetRadius
        } else {
            glassContainerView?.layer?.cornerRadius = targetRadius
        }

        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(targetFrame, display: true)
            } completionHandler: {
                Task { @MainActor in
                    panel.contentView?.needsLayout = true
                    panel.contentView?.layoutSubtreeIfNeeded()
                }
            }
        } else {
            panel.setFrame(targetFrame, display: true)
            panel.contentView?.needsLayout = true
            panel.contentView?.layoutSubtreeIfNeeded()
        }

        if isExpanded {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    private func currentScreenVisibleFrame() -> NSRect {
        (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func anchoredFrame(for size: NSSize) -> NSRect {
        let screenFrame = currentScreenVisibleFrame()
        let x = screenFrame.midX - (size.width / 2.0)
        let y = screenFrame.minY + bottomScreenMargin
        return NSRect(x: round(x), y: round(y), width: size.width, height: size.height)
    }

    private func embed(_ child: NSView, in container: NSView) {
        container.addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            child.topAnchor.constraint(equalTo: container.topAnchor),
            child.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }
}
