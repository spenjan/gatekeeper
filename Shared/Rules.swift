import Foundation

/// The house rules. The AI only judges how convincing a case is; everything here is
/// enforced in code, before or after the model runs.
enum Rules {
    /// Cases shorter than this are denied before the model runs.
    static let minimumWords = 5
    /// Grants are always one of these lengths. 15 is the shortest interval DeviceActivity allows.
    static let durations = [15, 30, 45, 60]
    /// This many denials for one app inside `cooldownWindow` starts a cooldown.
    static let cooldownDenials = 3
    static let cooldownWindow: TimeInterval = 10 * 60
    static let cooldownLength: TimeInterval = 5 * 60
    /// A denied case repeated word for word within this time is denied again without asking the model.
    static let repeatWindow: TimeInterval = 30 * 60
    /// Minutes before a grant ends that the warning arrives.
    static let warningMinutes = 2

    /// Free passes: this many, each one back `passWindow` after it's used (a rolling 7 days).
    static let passesPerWindow = 3
    static let passWindow: TimeInterval = 7 * 24 * 3600
    static let passMinutes = 15

    /// Your own house rules: at most this many, each at most this long.
    static let customRuleLimit = 12
    static let customRuleLength = 240
    /// Safari's content filter takes at most 50 sites by name.
    static let siteLimit = 50
    /// Offered on the site picker, one tap each.
    static let popularSites = ["youtube.com", "reddit.com", "instagram.com", "tiktok.com", "x.com",
                               "facebook.com", "netflix.com", "twitch.tv", "linkedin.com", "amazon.com"]

    /// "https://www.Reddit.com/r/x" becomes "reddit.com". Nil if it isn't a site name.
    static func domain(from text: String) -> String? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        if let cut = s.firstIndex(where: { "/?#:".contains($0) }) { s = String(s[..<cut]) }
        while s.hasSuffix(".") { s.removeLast() }
        if s.hasPrefix("www.") { s.removeFirst(4) }
        let labels = s.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, s.count <= 253,
              labels.allSatisfy({ !$0.isEmpty && $0.count <= 63 && !$0.hasPrefix("-") && !$0.hasSuffix("-")
                  && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }),
              let tld = labels.last, tld.count >= 2, tld.allSatisfy(\.isLetter)
        else { return nil }
        return s
    }

    /// Turning the gate off or taking apps out takes a case the judge accepts. If Apple
    /// Intelligence can't judge, it waits this long instead.
    static let unjudgedLooseningDelay: TimeInterval = 10 * 60

    /// How long ago a pass was used. Within one boot session the boot clock has to agree,
    /// so moving the date forward doesn't bring passes back early.
    static func elapsed(since use: PassUse, now: Date, bootClock: TimeInterval, bootSession: String?) -> TimeInterval {
        let wall = now.timeIntervalSince(use.at)
        if let s = use.bootSession, s == bootSession {
            return min(wall, bootClock - use.bootClock)
        }
        return wall
    }

    /// Passes still in the window, oldest first.
    static func spentPasses(_ uses: [PassUse], now: Date = .now, bootClock: TimeInterval = BootClock.now,
                            bootSession: String? = BootClock.session) -> [PassUse] {
        uses.filter { elapsed(since: $0, now: now, bootClock: bootClock, bootSession: bootSession) < passWindow }
            .sorted { $0.at < $1.at }
    }

    static func passesLeft(_ uses: [PassUse], now: Date = .now) -> Int {
        max(0, passesPerWindow - spentPasses(uses, now: now).count)
    }

    /// When the next pass comes back, if none are left.
    static func nextPassBack(_ uses: [PassUse], now: Date = .now) -> Date? {
        let spent = spentPasses(uses, now: now)
        guard spent.count >= passesPerWindow, let oldest = spent.first else { return nil }
        let bootSession = BootClock.session
        let left = passWindow - elapsed(since: oldest, now: now, bootClock: BootClock.now, bootSession: bootSession)
        return now.addingTimeInterval(max(0, left))
    }

    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    /// Snaps the model's suggestion to the nearest allowed length.
    static func snap(_ minutes: Int) -> Int {
        durations.min { abs($0 - minutes) < abs($1 - minutes) } ?? 15
    }

    /// When the current cooldown for an app ends, or nil if there is none. Denials are
    /// counted in streaks: once a streak triggers a cooldown, counting starts over.
    static func cooldownEnds(for key: String, rulings: [Ruling], now: Date = .now) -> Date? {
        let denials = rulings
            .filter { $0.appKey == key && $0.outcome == .denied }
            .map(\.at)
            .sorted()
        var streak: [Date] = []
        var lastCooldownEnd: Date?
        for at in denials {
            if let end = lastCooldownEnd, at < end { continue }
            streak = streak.filter { at.timeIntervalSince($0) <= cooldownWindow } + [at]
            if streak.count >= cooldownDenials {
                lastCooldownEnd = at.addingTimeInterval(cooldownLength)
                streak = []
            }
        }
        if let end = lastCooldownEnd, end > now { return end }
        return nil
    }

    /// True when the same words were just denied for this app.
    static func isRepeat(_ words: String, key: String, rulings: [Ruling], now: Date = .now) -> Bool {
        guard let last = rulings.last(where: { $0.appKey == key && $0.outcome.isHearing }),
              last.outcome == .denied,
              now.timeIntervalSince(last.at) < repeatWindow else { return false }
        return normalize(last.words) == normalize(words)
    }

    /// Tidies a ruling for display. Never shortens it: the whole ruling always shows.
    static func clean(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// A ruling as the user reads it: one sentence, capitalized, ending in a stop.
    static func sentence(_ text: String) -> String {
        var s = clean(text)
        guard let first = s.first else { return s }
        s = String(first).uppercased() + s.dropFirst()
        if let last = s.last, !".?!\u{2026}".contains(last) { s += "." }
        return s
    }

    private static func normalize(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }
            .split(separator: " ").joined(separator: " ")
    }
}

extension Date {
    /// "3:42 PM" in the user's locale.
    var clockTime: String { formatted(date: .omitted, time: .shortened) }

    /// "3:42 PM" today, otherwise "Tue 3:42 PM".
    var dayAndTime: String {
        Calendar.current.isDateInToday(self) ? clockTime
            : formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}
