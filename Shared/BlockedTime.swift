import Foundation

/// How long each gated app has been kept shut. One running tally per app,
/// settled every time the shield is recomputed. While an app is unlocked the
/// clock is paused and set to resume when the unlock runs out, so the count stays
/// right even if the monitor extension is late to re-lock.
enum BlockedTime {
    struct Entry: Codable, Equatable {
        /// Seconds already settled.
        var total: TimeInterval = 0
        /// When the clock (re)started counting. Nil: not counting. In the future: resumes then.
        var since: Date?

        func seconds(at now: Date = .now) -> TimeInterval {
            guard let since, since < now else { return total }
            return total + now.timeIntervalSince(since)
        }
    }

    private static let key = "blockedTime"

    static var entries: [String: Entry] {
        get {
            guard let data = Gate.defaults.data(forKey: key),
                  let map = try? JSONDecoder().decode([String: Entry].self, from: data) else { return [:] }
            return map
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { Gate.defaults.set(data, forKey: key) }
        }
    }

    static func seconds(for appKey: String, at now: Date = .now) -> TimeInterval {
        entries[appKey]?.seconds(at: now) ?? 0
    }

    static func entry(for appKey: String) -> Entry? { entries[appKey] }

    /// `shielded`: app keys behind the shield right now.
    /// `unlockedUntil`: app keys open on a grant, with when it ends.
    /// Every other key stops counting (gate off, or the app was removed).
    static func settle(now: Date = .now, shielded: Set<String>, unlockedUntil: [String: Date]) {
        var map = entries
        for appKey in Set(map.keys).union(shielded).union(unlockedUntil.keys) {
            var e = map[appKey] ?? Entry()
            if let since = e.since, since < now {
                e.total += now.timeIntervalSince(since)
                e.since = now
            }
            if shielded.contains(appKey) {
                if e.since == nil || e.since! > now { e.since = now }
            } else if let end = unlockedUntil[appKey] {
                e.since = max(end, now)
            } else {
                e.since = nil
            }
            map[appKey] = e
        }
        entries = map
    }
}

extension TimeInterval {
    /// "45s", "12m 09s", "4h 12m 09s", "3d 4h 12m".
    var tally: String {
        let s = Int(self)
        let d = s / 86_400, h = (s % 86_400) / 3600, m = (s % 3600) / 60, sec = s % 60
        if d > 0 { return "\(d)d \(h)h \(String(format: "%02d", m))m" }
        if h > 0 { return "\(h)h \(String(format: "%02d", m))m \(String(format: "%02d", sec))s" }
        if m > 0 { return "\(m)m \(String(format: "%02d", sec))s" }
        return "\(sec)s"
    }
}
