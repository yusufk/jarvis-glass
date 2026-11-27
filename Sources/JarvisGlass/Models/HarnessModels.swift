import Foundation

enum HarnessEngine: String, Sendable, CaseIterable, Identifiable {
    case kiro = "kiro"
    case kiroCrew = "kiro-crew"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .kiro: return "terminal.fill"
        case .kiroCrew: return "point.3.connected.trianglepath.dotted"
        }
    }
}

enum OperationStatus: String, Sendable {
    case running = "ACTIVE"
    case queued = "QUEUED"
    case idle = "STANDBY"
    case warning = "ATTENTION"
}

struct HarnessProject: Identifiable, Sendable, Equatable {
    let id: UUID
    var name: String
    var branch: String
    var engine: HarnessEngine
    var activeAgents: Int
    var status: OperationStatus
    var summary: String
    var path: String? = nil
}

struct QuickActionItem: Identifiable, Sendable {
    let id: UUID
    let title: String
    let subtitle: String
    let symbol: String
    let command: String
}

struct TranscriptEntry: Identifiable, Sendable, Equatable {
    enum Speaker: String, Sendable {
        case user = "YOU"
        case jarvis = "J.A.R.V.I.S."
        case harness = "KIRO-CREW"
    }

    let id: UUID
    let timestamp: Date
    let speaker: Speaker
    let message: String
    let tag: String?
}
