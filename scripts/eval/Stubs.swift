import Foundation

// Stand-ins for the few types in Shared/SharedState.swift that Judge.swift and Rules.swift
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

struct Ruling: Codable, Identifiable, Hashable {
    enum Outcome: String, Codable {
        case granted, denied, walkedAway, freePass
        var isHearing: Bool { self == .granted || self == .denied }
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
