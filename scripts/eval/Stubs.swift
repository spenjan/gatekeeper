import Foundation

// Stand-ins for the few types in Shared/SharedState.swift that OkieBrain.swift and Rules.swift
// touch. SharedState.swift itself needs FamilyControls and ManagedSettings, which a Mac
// command-line tool can't use. Keep these in step with the real ones.

enum BootClock {
    static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    static var session: String? { nil }
}

struct PassUse: Codable, Hashable {
    var at: Date
    var bootClock: TimeInterval
    var bootSession: String?
    var appKey: String?
}

struct HistoryEntry: Codable, Identifiable, Hashable {
    enum Outcome: String, Codable {
        case yes, no, walkedAway, freePass
        var wasAnswered: Bool { self == .yes || self == .no }
    }
    var id = UUID()
    var appKey: String
    var appName: String?
    var words: String
    var outcome: Outcome
    var reason: String
    var minutes: Int = 0
    var at: Date = .now
    var kind: ReasonKind?
}
