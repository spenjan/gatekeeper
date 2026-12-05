import CryptoKit
import FamilyControls
import Foundation
import ManagedSettings

/// State shared between the app and its extensions through the App Group.
enum Gate {
    static let appGroup = "group.com.spencerjanis.gatekeeper"
    static let store = ManagedSettingsStore(named: ManagedSettingsStore.Name("gatekeeper"))
    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }
}

/// One granted unlock of one app.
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

/// A free pass: everything behind the gate opens for a while, no case needed.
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

/// A rule the user wrote for themselves. The judge applies it on top of the built-in ones.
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

/// A plead waiting to be finished in the app (the banner couldn't be judged in the
/// background, or the user tapped the banner instead of replying).
struct AccessRequest: Codable, Equatable {
    var token: ApplicationToken
    var createdAt: Date
    var transcript: String? = nil
}

/// Every case heard, plus walk-aways. Kept on the device only.
struct Ruling: Codable, Identifiable, Hashable {
    enum Outcome: String, Codable {
        case granted, denied, walkedAway, freePass
        /// A case the judge actually ruled on.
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
        static let rulings = "rulings"
        static let expired = "expiredAt"
        static let onboarded = "onboarded"
        static let reasons = "blockReasons"
        static let passes = "passUses"
        static let everything = "everythingPass"
        static let customRules = "customRules"
        static let sites = "blockedSites"
        static let subscribed = "subscribed"
        static let okieSounds = "okieSounds"
        static let shieldFaces = "shieldFaces"
    }

    static let rulingLimit = 3000

    // MARK: Setup

    static var selection: FamilyActivitySelection {
        get { read(Key.selection) ?? FamilyActivitySelection() }
        set { write(newValue, Key.selection) }
    }

    static var isEnabled: Bool {
        get { Gate.defaults.bool(forKey: Key.enabled) }
        set { Gate.defaults.set(newValue, forKey: Key.enabled) }
    }

    /// Whether the app last saw an active subscription. Without one the gate is paused.
    static var subscribed: Bool {
        get { Gate.defaults.bool(forKey: Key.subscribed) }
        set { Gate.defaults.set(newValue, forKey: Key.subscribed) }
    }

    /// "Okie's sounds" in Settings: the app's chalk sounds and notification sounds. On by default.
    static var okieSounds: Bool {
        get { Gate.defaults.object(forKey: Key.okieSounds) as? Bool ?? true }
        set { Gate.defaults.set(newValue, forKey: Key.okieSounds) }
    }

    static var onboarded: Bool {
        get { Gate.defaults.bool(forKey: Key.onboarded) }
        set { Gate.defaults.set(newValue, forKey: Key.onboarded) }
    }


    // MARK: Why each app is blocked

    /// The user's own words, spoken when they put the app behind the gate. Keyed by app key.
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

    // MARK: Websites typed or checked by name

    /// Sites blocked in Safari by name, like "reddit.com". Separate from the picker's tokens.
    static var blockedSites: [String] {
        get { read(Key.sites) ?? [] }
        set { write(newValue, Key.sites) }
    }

    // MARK: Free passes

    static var passUses: [PassUse] {
        get { read(Key.passes) ?? [] }
        set { write(newValue, Key.passes) }
    }

    static var everythingPass: EverythingPass? {
        get { read(Key.everything) }
        set {
            if let newValue { write(newValue, Key.everything) } else { Gate.defaults.removeObject(forKey: Key.everything) }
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
            if let newValue { write(newValue, Key.pending) } else { Gate.defaults.removeObject(forKey: Key.pending) }
        }
    }

    // MARK: Rulings

    static var rulings: [Ruling] {
        get { read(Key.rulings) ?? [] }
        set { write(Array(newValue.suffix(rulingLimit)), Key.rulings) }
    }

    static func record(_ ruling: Ruling) {
        rulings = rulings + [ruling]
    }

    /// The most recent ruling for an app, if any.
    static func lastRuling(for key: String) -> Ruling? {
        rulings.last { $0.appKey == key && $0.outcome.isHearing }
    }

    // MARK: Expiry (for the shield's "Time's up" state)

    static func markExpired(_ key: String, at date: Date = .now) {
        var map = (Gate.defaults.dictionary(forKey: Key.expired) as? [String: Double]) ?? [:]
        map[key] = date.timeIntervalSince1970
        Gate.defaults.set(map, forKey: Key.expired)
    }

    static func expiredAt(_ key: String) -> Date? {
        guard let t = (Gate.defaults.dictionary(forKey: Key.expired) as? [String: Double])?[key] else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    // MARK: What each shield is showing

    /// The face the shield last drew per app key (or "site.<domain>"), so its buttons do
    /// what their labels said even if the state changed in between.
    static func shieldFace(for key: String) -> String? {
        (Gate.defaults.dictionary(forKey: Key.shieldFaces) as? [String: String])?[key]
    }

    static func setShieldFace(_ face: String, for key: String) {
        var map = (Gate.defaults.dictionary(forKey: Key.shieldFaces) as? [String: String]) ?? [:]
        guard map[key] != face else { return }
        map[key] = face
        Gate.defaults.set(map, forKey: Key.shieldFaces)
    }

    // MARK: Shield prompt debounce

    /// iOS can ask for the shield configuration several times per display.
    static func shouldPrompt(for key: String, now: Date = .now, every seconds: TimeInterval = 20) -> Bool {
        var stamps = (Gate.defaults.dictionary(forKey: Key.prompted) as? [String: Double]) ?? [:]
        if let last = stamps[key], now.timeIntervalSince1970 - last < seconds { return false }
        stamps[key] = now.timeIntervalSince1970
        Gate.defaults.set(stamps, forKey: Key.prompted)
        return true
    }

    // MARK: App names

    /// The main app only sees opaque tokens. The shield extension sees the display
    /// name, so it caches it here for prompts and rulings.
    static func appName(for token: ApplicationToken) -> String? {
        guard let key = key(for: token) else { return nil }
        return (Gate.defaults.dictionary(forKey: Key.names) as? [String: String])?[key]
    }

    static func setAppName(_ name: String, for token: ApplicationToken) {
        guard let key = key(for: token) else { return }
        var names = (Gate.defaults.dictionary(forKey: Key.names) as? [String: String]) ?? [:]
        guard names[key] != name else { return }
        names[key] = name
        Gate.defaults.set(names, forKey: Key.names)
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
        guard let data = Gate.defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func write<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { Gate.defaults.set(data, forKey: key) }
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

        // No subscription: the gate is paused, never a lock nobody can open.
        guard SharedState.isEnabled, SharedState.subscribed else {
            Gate.store.clearAllSettings()
            BlockedTime.settle(now: now, shielded: [], unlockedUntil: [:])
            return
        }

        // A free pass for everything: nothing is shielded until it runs out.
        if let pass {
            Gate.store.clearAllSettings()
            var openUntil: [String: Date] = [:]
            for token in SharedState.selection.applicationTokens {
                if let k = SharedState.key(for: token) { openUntil[k] = pass.expires }
            }
            BlockedTime.settle(now: now, shielded: [], unlockedUntil: openUntil)
            return
        }

        let unlocked = Set(live.map(\.token))
        let selection = SharedState.selection
        let apps = selection.applicationTokens.subtracting(unlocked)

        var openUntil: [String: Date] = [:]
        for grant in live where selection.applicationTokens.contains(grant.token) {
            if let k = SharedState.key(for: grant.token) { openUntil[k] = grant.expires }
        }
        BlockedTime.settle(now: now, shielded: Set(apps.compactMap { SharedState.key(for: $0) }),
                           unlockedUntil: openUntil)
        Gate.store.shield.applications = apps.isEmpty ? nil : apps
        Gate.store.shield.applicationCategories = selection.categoryTokens.isEmpty
            ? nil
            : .specific(selection.categoryTokens, except: unlocked)
        // Websites picked one by one, and the websites in picked categories.
        Gate.store.shield.webDomains = selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
        Gate.store.shield.webDomainCategories = selection.categoryTokens.isEmpty
            ? nil
            : .specific(selection.categoryTokens)
        // Websites added by name: Safari's own content filter blocks them.
        let sites = SharedState.blockedSites
        Gate.store.webContent.blockedByFilter = sites.isEmpty
            ? nil
            : .specific(Set(sites.map { WebDomain(domain: $0) }))
    }
}
