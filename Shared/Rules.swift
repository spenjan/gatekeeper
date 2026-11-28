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
    /// Rulings must fit a banner.
    static let maxReasonLength = 110
    /// Minutes before a grant ends that the warning arrives.
    static let warningMinutes = 2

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
        guard let last = rulings.last(where: { $0.appKey == key && $0.outcome != .walkedAway }),
              last.outcome == .denied,
              now.timeIntervalSince(last.at) < repeatWindow else { return false }
        return normalize(last.words) == normalize(words)
    }

    /// Trims a ruling to fit a banner, at a sentence boundary when possible.
    static func trim(_ reason: String) -> String {
        let text = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > maxReasonLength else { return text }
        let head = String(text.prefix(maxReasonLength))
        if let end = head.lastIndex(where: { ".!?".contains($0) }), head.distance(from: head.startIndex, to: end) > 30 {
            return String(head[...end])
        }
        let cut = head.lastIndex(of: " ") ?? head.endIndex
        return String(head[..<cut]) + "\u{2026}"
    }

    private static func normalize(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }
            .split(separator: " ").joined(separator: " ")
    }
}

extension Date {
    /// "3:42 PM" in the user's locale.
    var clockTime: String { formatted(date: .omitted, time: .shortened) }
}
