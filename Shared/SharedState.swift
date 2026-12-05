import CryptoKit
import FamilyControls
import Foundation
import ManagedSettings

/// State shared between the app and its extensions through the App Group.
enum OkieShared {
    static let appGroup = "group.com.spencerjanis.okie"
    static let store = ManagedSettingsStore(named: ManagedSettingsStore.Name("okie"))
    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }
}

/// One app, open for a while after Okie's yes or a free pass.
struct UnlockGrant: Codable, Identifiable, Hashable {
    var id: UUID
    var token: ApplicationToken
    var appName: String?
    var reason: String
    var minutes: Int
    var granted: Date
    var expires: Date
    /// Seconds since boot when granted (keeps counting while the phone sleeps). Changing
    /// the date or time zone moves `expires`, but not this.
    var bootClockAtGrant: TimeInterval? = nil

    /// Live until `expires` on the wall clock and `minutes` on the boot clock, whichever
    /// comes first. A restart during an unlock ends it.
    func isLive(now: Date = .now, bootClock: TimeInterval = BootClock.now) -> Bool {
        guard expires > now else { return false }
        guard let start = bootClockAtGrant else { return true }
        let elapsed = bootClock - start
        return elapsed >= 0 && elapsed < TimeInterval(minutes * 60)
    }
}

/// Time since boot, including sleep. Unaffected by changes to the date, time or time zone.
enum BootClock {
    static var now: TimeInterval { TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1_000_000_000 }

    /// Changes on every restart, so a boot-clock reading can be compared only within one session.
    static var session: String? {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }
}

/// A free pass: everything Okie holds opens for a while, no questions asked.
struct EverythingPass: Codable, Identifiable, Hashable {
    var id = UUID()
    var minutes: Int
    var granted: Date
    var expires: Date
    var bootClockAtGrant: TimeInterval

    /// Same rule as `UnlockGrant.isLive`: the wall clock and the boot clock both have to agree.
    func isLive(now: Date = .now, bootClock: TimeInterval = BootClock.now) -> Bool {
        guard expires > now else { return false }
        let elapsed = bootClock - bootClockAtGrant
        return elapsed >= 0 && elapsed < TimeInterval(minutes * 60)
    }
}

/// A rule the user wrote for themselves. Okie applies it on top of its own.
struct HouseRule: Codable, Identifiable, Hashable {
    var id = UUID()
    var text: String
}

/// One free pass spent. Passes come back `Rules.passWindow` after they're used.
struct PassUse: Codable, Hashable {
    var at: Date
    var bootClock: TimeInterval
    var bootSession: String?
    /// The app it opened, or nil for everything.
    var appKey: String?
}

/// An ask waiting in the app: the user tapped Okie's note for this app.
struct AccessRequest: Codable, Equatable {
    var token: ApplicationToken
    var createdAt: Date
    var transcript: String? = nil
}

/// Everything asked and what Okie said, plus walk-aways. Kept on the device only.
struct HistoryEntry: Codable, Identifiable, Hashable {
    enum Outcome: String, Codable {
        case yes, no, walkedAway, freePass
        /// An ask Okie actually answered.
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
    /// What kind of reason Okie heard. Nil for older entries and for anything Okie didn't sort.
    var kind: ReasonKind?
}

enum SharedState {
    private enum Key {
        static let selection = "selection"
        static let enabled = "enabled"
        static let grants = "grants"
        static let pending = "pendingRequest"
        static let names = "appNames"
        static let prompted = "lastPromptedAt"
        static let entries = "entries"
        static let expired = "expiredAt"
        static let onboarded = "onboarded"
        static let reasons = "blockReasons"
        static let passes = "passUses"
        static let everything = "everythingPass"
        static let customRules = "customRules"
        static let legacySites = "blockedSites"
        static let shieldStates = "shieldStates"
        static let subscribed = "subscribed"
        static let okieSounds = "okieSounds"
        static let shieldFaces = "shieldFaces"
    }

    /// History is kept for 90 days, and never more than this many entries.
    static let entryLimit = 1000
    static let entryAge: TimeInterval = 90 * 24 * 3600

    // MARK: Setup

    /// The apps Okie holds. Okie holds apps only: a picked category arrives as its apps
    /// (see `appsOnly`), and websites are dropped.
    static var selection: FamilyActivitySelection {
        get { appsOnly(read(Key.selection) ?? FamilyActivitySelection()) }
        set { write(appsOnly(newValue), Key.selection) }
    }

    /// A pick with only its apps kept. The picker is opened with whole categories turned
    /// into their apps, so nothing someone picked is lost here except websites.
    static func appsOnly(_ picked: FamilyActivitySelection) -> FamilyActivitySelection {
        var only = FamilyActivitySelection(includeEntireCategory: true)
        only.applicationTokens = picked.applicationTokens
        return only
    }

    static var isEnabled: Bool {
        get { OkieShared.defaults.bool(forKey: Key.enabled) }
        set { OkieShared.defaults.set(newValue, forKey: Key.enabled) }
    }

    /// Whether the app last saw an active subscription. Without one Okie holds nothing.
    static var subscribed: Bool {
        get { OkieShared.defaults.bool(forKey: Key.subscribed) }
        set { OkieShared.defaults.set(newValue, forKey: Key.subscribed) }
    }

    /// "Okie's sounds" in Settings: the app's chalk sounds and notification sounds. On by default.
    static var okieSounds: Bool {
        get { OkieShared.defaults.object(forKey: Key.okieSounds) as? Bool ?? true }
        set { OkieShared.defaults.set(newValue, forKey: Key.okieSounds) }
    }

    static var onboarded: Bool {
        get { OkieShared.defaults.bool(forKey: Key.onboarded) }
        set { OkieShared.defaults.set(newValue, forKey: Key.onboarded) }
    }


    // MARK: Why each app is blocked

    /// The user's own words, said when they gave Okie the app to hold. Keyed by app key.
    static var blockReasons: [String: String] {
        get { read(Key.reasons) ?? [:] }
        set { write(newValue, Key.reasons) }
    }

    static func blockReason(for key: String) -> String? {
        blockReasons[key].flatMap { $0.isEmpty ? nil : $0 }
    }

    // MARK: The user's own house rules

    static var customRules: [HouseRule] {
        get { read(Key.customRules) ?? [] }
        set { write(newValue, Key.customRules) }
    }

    // MARK: Free passes

    static var passUses: [PassUse] {
        get { read(Key.passes) ?? [] }
        set { write(newValue, Key.passes) }
    }

    static var everythingPass: EverythingPass? {
        get { read(Key.everything) }
        set {
            if let newValue { write(newValue, Key.everything) } else { OkieShared.defaults.removeObject(forKey: Key.everything) }
        }
    }

    // MARK: Grants and requests

    static var grants: [UnlockGrant] {
        get { read(Key.grants) ?? [] }
        set { write(newValue, Key.grants) }
    }

    static var pendingRequest: AccessRequest? {
        get { read(Key.pending) }
        set {
            if let newValue { write(newValue, Key.pending) } else { OkieShared.defaults.removeObject(forKey: Key.pending) }
        }
    }

    // MARK: History

    static var entries: [HistoryEntry] {
        get { read(Key.entries) ?? [] }
        set {
            let cutoff = Date.now.addingTimeInterval(-entryAge)
            let kept = Array(newValue.filter { $0.at > cutoff }.suffix(entryLimit))
            write(kept, Key.entries)
            write(ShieldState.all(from: kept), Key.shieldStates)
        }
    }

    static func record(_ entry: HistoryEntry) {
        entries = entries + [entry]
    }

    /// Walking away from an app. After a no, the shield and the app both offer "Okay, fine":
    /// only the first one counts, so one no is never two walk-aways.
    static func recordWalkAway(key: String, appName: String?, now: Date = .now) {
        let mine = entries.filter { $0.appKey == key }
        if let last = mine.last, last.outcome == .walkedAway,
           let hearing = mine.last(where: { $0.outcome.wasAnswered }), hearing.outcome == .no,
           last.at > hearing.at {
            return
        }
        record(HistoryEntry(appKey: key, appName: appName, words: "", outcome: .walkedAway, reason: "", at: now))
    }

    /// "Forget what I told you": everything older than an hour goes, and what's left keeps
    /// only what a nap or a repeat check needs, with the words taken out.
    static func forgetHistory(now: Date = .now) {
        entries = entries.filter { now.timeIntervalSince($0.at) < 3600 }.map {
            var r = $0
            r.words = ""
            r.reason = ""
            return r
        }
    }

    // MARK: What the shield needs to know

    /// Where each app's asking stands, kept small so the shield never reads the history.
    /// Rewritten whenever the history changes.
    static var shieldStates: [String: ShieldState] {
        read(Key.shieldStates) ?? [:]
    }

    static func shieldState(for key: String) -> ShieldState {
        shieldStates[key] ?? ShieldState()
    }

    /// The most recent entry for an app, if any.
    static func lastEntry(for key: String) -> HistoryEntry? {
        entries.last { $0.appKey == key && $0.outcome.wasAnswered }
    }

    // MARK: Expiry (for the shield's "Time's up" state)

    static func markExpired(_ key: String, at date: Date = .now) {
        var map = (OkieShared.defaults.dictionary(forKey: Key.expired) as? [String: Double]) ?? [:]
        map[key] = date.timeIntervalSince1970
        OkieShared.defaults.set(map, forKey: Key.expired)
    }

    static func expiredAt(_ key: String) -> Date? {
        guard let t = (OkieShared.defaults.dictionary(forKey: Key.expired) as? [String: Double])?[key] else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    // MARK: What each shield is showing

    /// The face the shield last drew per app key (or "site.<domain>"), so its buttons do
    /// what their labels said even if the state changed in between.
    static func shieldFace(for key: String) -> String? {
        (OkieShared.defaults.dictionary(forKey: Key.shieldFaces) as? [String: String])?[key]
    }

    static func setShieldFace(_ face: String, for key: String) {
        var map = (OkieShared.defaults.dictionary(forKey: Key.shieldFaces) as? [String: String]) ?? [:]
        guard map[key] != face else { return }
        map[key] = face
        OkieShared.defaults.set(map, forKey: Key.shieldFaces)
    }

    // MARK: Shield prompt debounce

    /// iOS can ask for the shield configuration several times per display.
    static func shouldPrompt(for key: String, now: Date = .now, every seconds: TimeInterval = 20) -> Bool {
        var stamps = (OkieShared.defaults.dictionary(forKey: Key.prompted) as? [String: Double]) ?? [:]
        if let last = stamps[key], now.timeIntervalSince1970 - last < seconds { return false }
        stamps[key] = now.timeIntervalSince1970
        OkieShared.defaults.set(stamps, forKey: Key.prompted)
        return true
    }

    // MARK: App names

    /// The main app only sees opaque tokens. The shield extension sees the display
    /// name, so it caches it here for prompts and history.
    static func appName(for token: ApplicationToken) -> String? {
        guard let key = key(for: token) else { return nil }
        return (OkieShared.defaults.dictionary(forKey: Key.names) as? [String: String])?[key]
    }

    static func setAppName(_ name: String, for token: ApplicationToken) {
        guard let key = key(for: token) else { return }
        var names = (OkieShared.defaults.dictionary(forKey: Key.names) as? [String: String]) ?? [:]
        guard names[key] != name else { return }
        names[key] = name
        OkieShared.defaults.set(names, forKey: Key.names)
    }

    // MARK: Token encoding

    /// A short, stable key per app, safe for notification identifiers and lookups.
    static func key(for token: ApplicationToken) -> String? {
        guard let data = try? JSONEncoder().encode(token) else { return nil }
        return SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    static func tokenString(_ token: ApplicationToken) -> String? {
        (try? JSONEncoder().encode(token))?.base64EncodedString()
    }

    static func token(from string: String) -> ApplicationToken? {
        guard let data = Data(base64Encoded: string) else { return nil }
        return try? JSONDecoder().decode(ApplicationToken.self, from: data)
    }

    private static func read<T: Decodable>(_ key: String) -> T? {
        guard let data = OkieShared.defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func write<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { OkieShared.defaults.set(data, forKey: key) }
    }
}

enum ShieldManager {
    /// Recomputes the shield from the selection minus apps with a live unlock.
    /// Pass `ending` to drop a specific grant (used when its monitor interval ends).
    static func apply(now: Date = .now, ending grantID: UUID? = nil) {
        let live = SharedState.grants.filter { $0.isLive(now: now) && $0.id != grantID }
        SharedState.grants = live
        var pass = SharedState.everythingPass
        if let p = pass, !p.isLive(now: now) || p.id == grantID {
            SharedState.everythingPass = nil
            pass = nil
        }

        // No subscription: Okie is paused, never a lock nobody can open.
        // A free pass for everything: nothing is held until it runs out.
        guard SharedState.isEnabled, SharedState.subscribed, pass == nil else {
            OkieShared.store.clearAllSettings()
            return
        }

        let unlocked = Set(live.map(\.token))
        let apps = SharedState.selection.applicationTokens.subtracting(unlocked)
        OkieShared.store.shield.applications = apps.isEmpty ? nil : apps
        // Okie holds apps only. These clear anything an earlier build left behind.
        OkieShared.store.shield.applicationCategories = nil
        OkieShared.store.shield.webDomains = nil
        OkieShared.store.shield.webDomainCategories = nil
        OkieShared.store.webContent.blockedByFilter = nil
    }
}

/// Where one app's asking stands, for the shield.
struct ShieldState: Codable, Equatable {
    /// Okie's napping until then.
    var napUntil: Date?
    /// One more ask is open until then.
    var askAgainUntil: Date?

    /// Every app with a nap or a second ask still open.
    static func all(from entries: [HistoryEntry], now: Date = .now) -> [String: ShieldState] {
        let recent = entries.filter { now.timeIntervalSince($0.at) < 3600 && $0.outcome.wasAnswered }
        var states: [String: ShieldState] = [:]
        for key in Set(recent.map(\.appKey)) {
            let state = ShieldState(napUntil: Rules.napEnds(for: key, entries: recent, now: now),
                                    askAgainUntil: Rules.secondAskOpenUntil(for: key, entries: recent, now: now))
            if state != ShieldState() { states[key] = state }
        }
        return states
    }
}
