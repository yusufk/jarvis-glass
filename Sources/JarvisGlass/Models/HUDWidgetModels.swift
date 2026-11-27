import Foundation

/// Width tiers for dynamic HUD cards inside the single GlassEffectContainer.
enum HUDWidgetWidth: String, Codable, Sendable, CaseIterable {
    case compact
    case standard
    case wide

    var points: CGFloat {
        switch self {
        case .compact: return 245
        case .standard: return 305
        case .wide: return 385
        }
    }
}

enum HUDSeverity: String, Codable, Sendable {
    case nominal
    case warning
    case critical
}

struct MetricGaugePayload: Codable, Sendable, Equatable {
    var value: Double
    var maxValue: Double
    var unit: String
    var subtitle: String
    var warningThreshold: Double
    var criticalThreshold: Double

    var fraction: Double {
        guard maxValue > 0 else { return 0 }
        return min(max(value / maxValue, 0), 1)
    }
}

struct ChecklistEntry: Identifiable, Codable, Sendable, Equatable {
    var id: UUID = UUID()
    var title: String
    var isDone: Bool = false
}

struct ChecklistPayload: Codable, Sendable, Equatable {
    var items: [ChecklistEntry]
}

struct KeyValueRow: Identifiable, Codable, Sendable, Equatable {
    var id: UUID = UUID()
    var key: String
    var value: String
}

struct KeyValuePayload: Codable, Sendable, Equatable {
    var rows: [KeyValueRow]
}

struct StatusBannerPayload: Codable, Sendable, Equatable {
    var message: String
    var detail: String
    var severity: HUDSeverity
}

/// Composable native Liquid Glass building blocks so an embedded AI session can
/// construct brand-new interactive panels on the fly with zero app restart.
enum HUDBlock: Identifiable, Codable, Sendable, Equatable {
    case text(id: UUID = UUID(), content: String, monospaced: Bool = false)
    case metric(id: UUID = UUID(), label: String, value: Double, maxValue: Double, unit: String)
    case keyValue(id: UUID = UUID(), key: String, value: String)
    case actionButton(id: UUID = UUID(), label: String, symbol: String, command: String)
    case divider(id: UUID = UUID())

    var id: UUID {
        switch self {
        case .text(let id, _, _): return id
        case .metric(let id, _, _, _, _): return id
        case .keyValue(let id, _, _): return id
        case .actionButton(let id, _, _, _): return id
        case .divider(let id): return id
        }
    }
}

struct CustomPanelPayload: Codable, Sendable, Equatable {
    var blocks: [HUDBlock]
}

/// All built-in and dynamically generated HUD component types.
enum HUDWidgetKind: Codable, Sendable, Equatable {
    case systemTelemetry
    case harnessOps
    case liveTranscript
    case metricGauge(MetricGaugePayload)
    case checklist(ChecklistPayload)
    case keyValue(KeyValuePayload)
    case statusBanner(StatusBannerPayload)
    case customPanel(CustomPanelPayload)
}

/// A single live visual component on the J.A.R.V.I.S. HUD canvas.
struct HUDWidget: Identifiable, Codable, Sendable, Equatable {
    var id: String
    var code: String
    var title: String
    var width: HUDWidgetWidth
    var kind: HUDWidgetKind
}

/// Declarative, JSON-serializable mutations that either the in-HUD chat or an
/// external AI harness (`kiro` / `kiro-crew`) can emit to mutate the HUD live.
enum HUDMutation: Codable, Sendable {
    case add(HUDWidget)
    case remove(id: String)
    case rename(id: String, title: String)
    case resize(id: String, width: HUDWidgetWidth)
    case updateMetric(id: String, value: Double, subtitle: String?)
    case addChecklistItem(id: String, item: String)
    case toggleChecklistItem(id: String, index: Int)
    case upsertKeyValue(id: String, key: String, value: String)
    case updateStatus(id: String, message: String, severity: HUDSeverity?)
    case move(id: String, toIndex: Int)
    case resetDefault
}
