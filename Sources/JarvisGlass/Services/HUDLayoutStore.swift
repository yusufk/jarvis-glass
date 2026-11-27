import Foundation
import Observation
import SwiftUI

/// Dynamic, observable layout engine for the J.A.R.V.I.S. HUD.
/// Supports adding, modifying, resizing, reordering, and removing native SwiftUI
/// Liquid Glass components on the fly from chat directives or JSON mutations.
@MainActor
@Observable
final class HUDLayoutStore {
    private(set) var widgets: [HUDWidget] = HUDLayoutStore.defaultWidgets
    var glassAppearance: GlassAppearance = .pane
    private var dynamicSequence: Int = 4
    private var isReloadingFromDisk = false

    init() {
        loadPersistedLayoutIfPresent()
    }

    func loadPersistedLayoutIfPresent() {
        let url = EmbeddedSessionContext.layoutFileURL
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([HUDWidget].self, from: data),
              !decoded.isEmpty else {
            persistLayoutToDisk()
            return
        }
        isReloadingFromDisk = true
        widgets = decoded
        dynamicSequence = max(decoded.count + 1, 4)
        isReloadingFromDisk = false
    }

    /// Hot-reloads the HUD layout immediately when an embedded session edits `hud-layout.json`.
    @discardableResult
    func reloadFromDisk() -> Bool {
        let url = EmbeddedSessionContext.layoutFileURL
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([HUDWidget].self, from: data),
              decoded != widgets else {
            return false
        }
        isReloadingFromDisk = true
        widgets = decoded
        dynamicSequence = max(decoded.count + 1, 4)
        isReloadingFromDisk = false
        return true
    }

    func persistLayoutToDisk() {
        guard !isReloadingFromDisk else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(widgets) {
            try? data.write(to: EmbeddedSessionContext.layoutFileURL, options: .atomic)
        }
    }

    static var defaultWidgets: [HUDWidget] {
        [
            HUDWidget(
                id: "telemetry",
                code: "TEL.01",
                title: "SYSTEM TELEMETRY",
                width: .compact,
                kind: .systemTelemetry
            ),
            HUDWidget(
                id: "ops",
                code: "CTX.02",
                title: "HARNESS OPS",
                width: .standard,
                kind: .harnessOps
            ),
            HUDWidget(
                id: "transcript",
                code: "TRN.03",
                title: "LIVE TRANSCRIPT",
                width: .wide,
                kind: .liveTranscript
            )
        ]
    }

    var hasTranscriptWidget: Bool {
        widgets.contains {
            if case .liveTranscript = $0.kind { return true }
            return false
        }
    }

    /// Preferred total width for the expanded HUD window based on active widgets.
    var preferredExpandedWidth: CGFloat {
        let contentWidth = widgets.reduce(CGFloat(0)) { $0 + $1.width.points }
        let spacing = CGFloat(max(widgets.count - 1, 0)) * 12
        let chromePadding: CGFloat = 60
        return min(max(contentWidth + spacing + chromePadding, 480), 1340)
    }

    // MARK: - Mutation Execution

    @discardableResult
    func apply(_ mutation: HUDMutation) -> String {
        defer { persistLayoutToDisk() }
        switch mutation {
        case .add(let widget):
            if let existingIndex = index(matching: widget.id) {
                widgets[existingIndex] = widget
                return "Updated widget `\(widget.id)` (\(widget.title))."
            }
            widgets.append(widget)
            return "Added widget `\(widget.id)` [\(widget.code) // \(widget.title)]."

        case .remove(let query):
            guard let idx = index(matching: query) else {
                return "No widget matching `\(query)`. Active IDs: \(widgetIDSummary)."
            }
            let removed = widgets.remove(at: idx)
            return "Removed widget `\(removed.id)` (\(removed.title))."

        case .rename(let query, let newTitle):
            guard let idx = index(matching: query) else {
                return "No widget matching `\(query)` to rename."
            }
            widgets[idx].title = newTitle.uppercased()
            return "Renamed `\(widgets[idx].id)` to \(widgets[idx].title)."

        case .resize(let query, let width):
            guard let idx = index(matching: query) else {
                return "No widget matching `\(query)` to resize."
            }
            widgets[idx].width = width
            return "Resized `\(widgets[idx].id)` to \(width.rawValue)."

        case .updateMetric(let query, let value, let subtitle):
            guard let idx = index(matching: query) else {
                return "No metric widget matching `\(query)`."
            }
            guard case .metricGauge(var payload) = widgets[idx].kind else {
                return "Widget `\(widgets[idx].id)` is not a metric gauge."
            }
            payload.value = value
            if let subtitle { payload.subtitle = subtitle }
            widgets[idx].kind = .metricGauge(payload)
            return "Updated `\(widgets[idx].id)` to \(String(format: "%.1f", value))\(payload.unit)."

        case .addChecklistItem(let query, let item):
            guard let idx = index(matching: query) else {
                return "No checklist widget matching `\(query)`."
            }
            guard case .checklist(var payload) = widgets[idx].kind else {
                return "Widget `\(widgets[idx].id)` is not a checklist."
            }
            payload.items.append(ChecklistEntry(title: item))
            widgets[idx].kind = .checklist(payload)
            return "Added item to `\(widgets[idx].id)`: \"\(item)\"."

        case .toggleChecklistItem(let query, let itemIndex):
            guard let idx = index(matching: query) else {
                return "No checklist widget matching `\(query)`."
            }
            guard case .checklist(var payload) = widgets[idx].kind,
                  payload.items.indices.contains(itemIndex) else {
                return "Checklist item index out of range for `\(query)`."
            }
            payload.items[itemIndex].isDone.toggle()
            widgets[idx].kind = .checklist(payload)
            let state = payload.items[itemIndex].isDone ? "complete" : "pending"
            return "Marked \"\(payload.items[itemIndex].title)\" \(state)."

        case .upsertKeyValue(let query, let key, let value):
            guard let idx = index(matching: query) else {
                return "No key-value widget matching `\(query)`."
            }
            guard case .keyValue(var payload) = widgets[idx].kind else {
                return "Widget `\(widgets[idx].id)` is not a key-value panel."
            }
            if let rowIdx = payload.rows.firstIndex(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame }) {
                payload.rows[rowIdx].value = value
            } else {
                payload.rows.append(KeyValueRow(key: key.uppercased(), value: value))
            }
            widgets[idx].kind = .keyValue(payload)
            return "Set \(key.uppercased()) = \(value) on `\(widgets[idx].id)`."

        case .updateStatus(let query, let message, let severity):
            guard let idx = index(matching: query) else {
                return "No status widget matching `\(query)`."
            }
            guard case .statusBanner(var payload) = widgets[idx].kind else {
                return "Widget `\(widgets[idx].id)` is not a status banner."
            }
            payload.message = message
            if let severity { payload.severity = severity }
            widgets[idx].kind = .statusBanner(payload)
            return "Updated status banner `\(widgets[idx].id)`."

        case .move(let query, let toIndex):
            guard let idx = index(matching: query) else {
                return "No widget matching `\(query)` to reorder."
            }
            let clamped = min(max(toIndex, 0), max(widgets.count - 1, 0))
            let item = widgets.remove(at: idx)
            widgets.insert(item, at: clamped)
            return "Moved `\(item.id)` to slot \(clamped + 1)."

        case .resetDefault:
            widgets = Self.defaultWidgets
            dynamicSequence = 4
            return "Restored default 3-panel HUD layout (telemetry, ops, transcript)."
        }
    }

    func toggleChecklistItem(widgetID: String, itemID: UUID) {
        guard let idx = widgets.firstIndex(where: { $0.id == widgetID }),
              case .checklist(var payload) = widgets[idx].kind,
              let itemIdx = payload.items.firstIndex(where: { $0.id == itemID }) else { return }
        payload.items[itemIdx].isDone.toggle()
        widgets[idx].kind = .checklist(payload)
        persistLayoutToDisk()
    }

    func cycleWidth(widgetID: String) {
        guard let idx = widgets.firstIndex(where: { $0.id == widgetID }) else { return }
        let next: HUDWidgetWidth = switch widgets[idx].width {
        case .compact: .standard
        case .standard: .wide
        case .wide: .compact
        }
        widgets[idx].width = next
        persistLayoutToDisk()
    }

    // MARK: - Chat Directive & JSON Parser

    /// Parses either a raw JSON `HUDMutation` or a natural-language UI directive from chat.
    /// Returns a confirmation string if handled as a UI mutation, or `nil` if the input
    /// should be routed to the `kiro` / `kiro-crew` harness instead.
    func handleChatDirective(_ rawInput: String) -> String? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Direct JSON HUDMutation payload (for kiro / kiro-crew tool calls or power users)
        if trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8) {
            if let mutation = try? JSONDecoder().decode(HUDMutation.self, from: data) {
                return apply(mutation)
            }
        }

        let lower = trimmed.lowercased()

        // 2. Layout introspection & reset
        if lower == "list widgets" || lower == "widgets" || lower == "hud list" {
            let list = widgets.map { "\($0.id) [\($0.code) · \($0.width.rawValue)]" }.joined(separator: ", ")
            return "Active HUD widgets (\(widgets.count)): \(list)"
        }

        if lower == "reset layout" || lower == "reset hud" {
            return apply(.resetDefault)
        }

        // 2b. Live glass translucency mode: "glass pane|frosted|tinted"
        if lower == "glass" {
            return "Glass mode: \(glassAppearance.label) (\(glassAppearance.rawValue)). Options: glass pane | glass frosted | glass tinted."
        }
        if lower.hasPrefix("glass ") {
            let mode = lower.replacingOccurrences(of: "glass ", with: "").trimmingCharacters(in: .whitespaces)
            if let parsed = GlassAppearance(rawValue: mode) {
                glassAppearance = parsed
                return "Switched HUD surface to \(parsed.label)."
            }
            if mode == "clear" || mode == "transparent" {
                glassAppearance = .pane
                return "Switched HUD surface to \(GlassAppearance.pane.label)."
            }
            return "Unknown glass mode `\(mode)`. Try: glass pane | glass frosted | glass tinted."
        }

        // 3. Remove / hide widget
        if lower.hasPrefix("remove ") || lower.hasPrefix("delete ") || lower.hasPrefix("hide ") {
            let target = trimmed.split(separator: " ", maxSplits: 1).dropFirst().joined()
            return apply(.remove(id: target))
        }

        // 4. Resize widget: "resize <id> compact|standard|wide"
        if lower.hasPrefix("resize ") {
            let parts = trimmed.split(separator: " ")
            if parts.count >= 3,
               let sizeWord = parts.last?.lowercased(),
               let width = HUDWidgetWidth(rawValue: sizeWord) {
                let target = parts.dropFirst().dropLast().joined(separator: " ")
                return apply(.resize(id: target, width: width))
            }
            return "Usage: resize <widget-id> compact|standard|wide"
        }

        // 5. Rename widget: "rename <id> to <new title>"
        if lower.hasPrefix("rename "), let range = trimmed.range(of: " to ", options: .caseInsensitive) {
            let idPart = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 7)..<range.lowerBound])
                .trimmingCharacters(in: .whitespaces)
            let titlePart = String(trimmed[range.upperBound...])
                .trimmingCharacters(in: .whitespaces)
            if !idPart.isEmpty, !titlePart.isEmpty {
                return apply(.rename(id: idPart, title: titlePart))
            }
        }

        // 6. Update metric value: "set <id> <number>" or "update <id> <number>"
        if lower.hasPrefix("set ") || lower.hasPrefix("update ") {
            let rest = trimmed.split(separator: " ", maxSplits: 1).dropFirst().joined()
            if let eqRange = rest.range(of: "=") {
                // Key-value update: "set <id> key=value"
                let lhs = String(rest[..<eqRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                let val = String(rest[eqRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                let lhsParts = lhs.split(separator: " ", maxSplits: 1)
                if lhsParts.count == 2 {
                    return apply(.upsertKeyValue(id: String(lhsParts[0]), key: String(lhsParts[1]), value: val))
                }
            }
            let tokens = rest.split(separator: " ")
            if tokens.count >= 2,
               let number = extractNumber(from: String(tokens.last!)) {
                let target = tokens.dropLast().joined(separator: " ")
                return apply(.updateMetric(id: target, value: number, subtitle: nil))
            }
        }

        // 7. Add widget commands
        if lower.hasPrefix("add ") || lower.hasPrefix("create ") || lower.hasPrefix("show ") {
            let rest = trimmed.split(separator: " ", maxSplits: 1).dropFirst().joined()
            return parseAddDirective(rest)
        }

        return nil
    }

    // MARK: - Private Helpers

    private func parseAddDirective(_ rest: String) -> String {
        let lower = rest.lowercased()

        // Built-in core panels
        if lower.contains("telemetry") {
            return apply(.add(Self.defaultWidgets[0]))
        }
        if lower == "ops" || lower.contains("harness") || lower.contains("context") {
            return apply(.add(Self.defaultWidgets[1]))
        }
        if lower.contains("transcript") || lower.contains("chat") {
            return apply(.add(Self.defaultWidgets[2]))
        }

        // Dynamic Metric Gauge: "add metric GPU Load 64%" or "add gauge Latency 42ms"
        if lower.hasPrefix("metric ") || lower.hasPrefix("gauge ") {
            let spec = rest.split(separator: " ", maxSplits: 1).dropFirst().joined()
            let tokens = spec.split(separator: " ")
            var value: Double = 50
            var unit = "%"
            var titleTokens = tokens

            if let last = tokens.last, let parsed = extractNumber(from: String(last)) {
                value = parsed
                let strippedUnit = String(last).trimmingCharacters(in: CharacterSet(charactersIn: "0123456789.-"))
                if !strippedUnit.isEmpty { unit = strippedUnit }
                titleTokens = Array(tokens.dropLast())
            }

            let title = titleTokens.isEmpty ? "METRIC" : titleTokens.joined(separator: " ").uppercased()
            let id = makeSlug(from: title)
            let code = nextCode(prefix: "MTR")
            let maxValue: Double = unit == "%" ? 100 : max(value * 1.5, 100)

            let widget = HUDWidget(
                id: id,
                code: code,
                title: title,
                width: .compact,
                kind: .metricGauge(
                    MetricGaugePayload(
                        value: value,
                        maxValue: maxValue,
                        unit: unit,
                        subtitle: "LIVE TELEMETRY CHANNEL",
                        warningThreshold: 0.78,
                        criticalThreshold: 0.92
                    )
                )
            )
            return apply(.add(widget))
        }

        // Dynamic Checklist: "add checklist Deploy: build, test, ship"
        if lower.hasPrefix("checklist ") || lower.hasPrefix("tasks ") {
            let spec = rest.split(separator: " ", maxSplits: 1).dropFirst().joined()
            let parts = spec.split(separator: ":", maxSplits: 1)
            let title = String(parts.first ?? "CHECKLIST").trimmingCharacters(in: .whitespaces).uppercased()
            let rawItems = parts.count > 1
                ? String(parts[1]).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                : ["Verify kiro spec", "Run test suite", "Review crew output"]

            let widget = HUDWidget(
                id: makeSlug(from: title),
                code: nextCode(prefix: "CHK"),
                title: title,
                width: .compact,
                kind: .checklist(
                    ChecklistPayload(items: rawItems.map { ChecklistEntry(title: $0) })
                )
            )
            return apply(.add(widget))
        }

        // Dynamic Key-Value Panel: "add kv Cluster: nodes=4, region=us-west, mode=auto"
        if lower.hasPrefix("kv ") || lower.hasPrefix("table ") || lower.hasPrefix("info ") {
            let spec = rest.split(separator: " ", maxSplits: 1).dropFirst().joined()
            let parts = spec.split(separator: ":", maxSplits: 1)
            let title = String(parts.first ?? "DATA MATRIX").trimmingCharacters(in: .whitespaces).uppercased()
            var rows: [KeyValueRow] = []

            if parts.count > 1 {
                for pair in String(parts[1]).split(separator: ",") {
                    let kv = pair.split(separator: "=", maxSplits: 1)
                    if kv.count == 2 {
                        rows.append(
                            KeyValueRow(
                                key: kv[0].trimmingCharacters(in: .whitespaces).uppercased(),
                                value: kv[1].trimmingCharacters(in: .whitespaces)
                            )
                        )
                    }
                }
            }
            if rows.isEmpty {
                rows = [
                    KeyValueRow(key: "ENGINE", value: "kiro-crew"),
                    KeyValueRow(key: "STATE", value: "NOMINAL")
                ]
            }

            let widget = HUDWidget(
                id: makeSlug(from: title),
                code: nextCode(prefix: "DAT"),
                title: title,
                width: .compact,
                kind: .keyValue(KeyValuePayload(rows: rows))
            )
            return apply(.add(widget))
        }

        // Dynamic Status Banner: "add status Build Alert: 2 specs need review warning"
        if lower.hasPrefix("status ") || lower.hasPrefix("alert ") || lower.hasPrefix("banner ") {
            let spec = rest.split(separator: " ", maxSplits: 1).dropFirst().joined()
            let severity: HUDSeverity = lower.contains("critical") || lower.contains("error")
                ? .critical
                : (lower.contains("warning") || lower.contains("alert") ? .warning : .nominal)
            let parts = spec.split(separator: ":", maxSplits: 1)
            let title = String(parts.first ?? "STATUS").trimmingCharacters(in: .whitespaces).uppercased()
            let message = parts.count > 1
                ? String(parts[1]).trimmingCharacters(in: .whitespaces)
                : spec

            let widget = HUDWidget(
                id: makeSlug(from: title),
                code: nextCode(prefix: "STS"),
                title: title,
                width: .compact,
                kind: .statusBanner(
                    StatusBannerPayload(
                        message: message,
                        detail: "SOURCE: LIVE CHAT DIRECTIVE",
                        severity: severity
                    )
                )
            )
            return apply(.add(widget))
        }

        // Default fallback: create a status/info card with the requested name
        let title = rest.uppercased()
        let widget = HUDWidget(
            id: makeSlug(from: title),
            code: nextCode(prefix: "DYN"),
            title: title,
            width: .compact,
            kind: .statusBanner(
                StatusBannerPayload(
                    message: "Dynamic panel initialized on demand.",
                    detail: "TRY: add metric GPU 64% · add checklist Deploy: build, test",
                    severity: .nominal
                )
            )
        )
        return apply(.add(widget))
    }

    private func index(matching query: String) -> Int? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exactID = widgets.firstIndex(where: { $0.id.lowercased() == q }) {
            return exactID
        }
        if let exactCode = widgets.firstIndex(where: { $0.code.lowercased() == q }) {
            return exactCode
        }
        return widgets.firstIndex {
            $0.id.lowercased().contains(q) || $0.title.lowercased().contains(q)
        }
    }

    private var widgetIDSummary: String {
        widgets.map(\.id).joined(separator: ", ")
    }

    private func makeSlug(from title: String) -> String {
        let allowed = title.lowercased().map { ch -> Character in
            ch.isLetter || ch.isNumber ? ch : "-"
        }
        let collapsed = String(allowed)
            .split(separator: "-")
            .joined(separator: "-")
        return collapsed.isEmpty ? "widget-\(dynamicSequence)" : collapsed
    }

    private func nextCode(prefix: String) -> String {
        defer { dynamicSequence += 1 }
        return String(format: "%@.%02d", prefix, dynamicSequence)
    }

    private func extractNumber(from token: String) -> Double? {
        let filtered = token.filter { "0123456789.-".contains($0) }
        return Double(filtered)
    }
}
