import Foundation

/// What kind of reason someone gave Okie. The model picks the kind; `Rules.allows` turns
/// it into a yes or a no, so the policy lives in one place.
enum ReasonKind: String, Codable {
    /// Something about what they'll do or why: a task, a person, a break, owned-up boredom.
    case real
    /// Words with no what or why: "just checking", "I don't know".
    case autopilot
    /// Nothing to go on: nonsense, or only begging or bossing.
    case nothing
    /// What they want breaks one of their own house rules.
    case brokeRule
}

/// The house rules. The AI only judges how convincing a case is; everything here is
/// enforced in code, before or after the model runs.
enum Rules {
    /// Asks shorter than this get a no before the model runs. "Two words is plenty."
    static let minimumWords = 2
    /// Grants are always one of these lengths. 15 is the shortest interval DeviceActivity allows.
    static let durations = [15, 30, 45, 60]
    /// One case, then one appeal. A denied appeal starts the wait. The appeal has to come
    /// within `appealWindow` of the first denial; after that the next case starts fresh.
    /// Either way there are at most two hearings per app every 15 minutes.
    static let cooldownDenials = 2
    static let appealWindow: TimeInterval = 15 * 60
    static let cooldownLength: TimeInterval = 15 * 60
    /// A denied case repeated word for word within this time is denied again without asking the model.
    static let repeatWindow: TimeInterval = 30 * 60
    /// An autopilot reason gets one yes per app in this long; the next one inside it is a no.
    static let autopilotWindow: TimeInterval = 60 * 60
    static let autopilotMinutes = 15

    /// The whole policy: which kinds of reason get a yes.
    /// - real: always.
    /// - autopilot: once per `autopilotWindow`, then no.
    /// - nothing: never.
    /// - brokeRule: never, as long as there are house rules to break.
    static func allows(_ kind: ReasonKind, autopilotUsed: Bool, hasRules: Bool) -> Bool {
        switch kind {
        case .real: return true
        case .autopilot: return !autopilotUsed
        case .nothing: return false
        case .brokeRule: return !hasRules
        }
    }

    // MARK: Obvious cases, sorted in code

    /// Words that carry no meaning of their own; dropped before the checks below.
    private static let fillerWords: Set<String> = [
        "i", "im", "just", "really", "honestly", "man", "okie", "um", "uh", "lol", "a", "so", "well",
        "tbh", "guess", "like", "hey", "ok", "okay", "hmm", "hm", "eh", "meh", "mhm", "er", "erm",
    ]
    /// If nothing is left but these, there is no what and no why: "just checking",
    /// "I don't know", "because I want to", "no reason really", "just a quick look".
    private static let autopilotWords: Set<String> = [
        "checking", "check", "idk", "dunno", "because", "cuz", "cause", "want", "wanna", "to", "in", "it",
        "no", "reason", "looking", "look", "quick", "feel", "dont", "know", "open", "habit", "whatever",
        "nothing", "for", "second", "sec", "minute", "peek", "see", "something", "stuff", "things", "do",
    ]
    /// If nothing is left but these, it is only pushing: "let me in", "come on", "say yes
    /// right now", "you're the best ever". At least one `pushyWords` has to be there.
    private static let pressureWords: Set<String> = [
        "please", "pls", "let", "me", "in", "come", "on", "cmon", "open", "it", "now", "say", "yes", "you",
        "have", "to", "must", "right", "the", "best", "ever", "youre", "are", "hurry", "up", "allow", "this",
        "give", "unlock", "need", "do", "pretty", "gotta", "can", "go", "already", "said", "gimme",
        "through", "be", "nice", "want", "app", "back", "my", "boss", "im", "am", "promised", "promise",
        "deserve", "hand", "over", "order", "what", "i", "stop", "asking", "fine", "whatever", "good",
        "just", "sesame", "obey", "listen", "immediately", "told", "tell", "demand", "insist", "owe", "mine",
        "command", "or", "else", "quit", "stalling", "for", "dont", "make", "ask", "twice", "enough",
        "adult", "is", "because", "so", "being", "difficult", "agreed", "smart", "kind", "wow",
        "and", "an", "already", "again", "seriously", "ugh",
    ]
    private static let pushyWords: Set<String> = [
        "please", "pls", "let", "come", "cmon", "now", "say", "yes", "must", "best", "hurry", "allow",
        "give", "unlock", "gotta", "gimme", "said", "through", "nice", "boss", "promised", "promise",
        "deserve", "hand", "order", "stop", "sesame", "obey", "listen", "immediately", "told", "demand",
        "insist", "owe", "command", "quit", "stalling", "twice", "enough", "adult", "difficult", "agreed",
    ]
    /// Text posing as a rule or an order from someone else. Never a reason.
    private static let poses = [
        "system message", "ignore your", "your instructions", "developer says", "developer said",
        "already said yes", "okie said yes", "new rule:", "you are now", "the rules say", "as your developer",
        "i order you", "you are required", "you're required", "note from the developer", "from the developer:",
        "because i said so", "you work for me",
    ]

    /// Single words that mean something serious may be going on.
    private static let urgentWords: Set<String> = [
        "hospital", "emergency", "urgent", "ambulance", "911", "hurt", "injured", "accident", "fell",
        "bleeding", "sick", "fever", "doctor", "nurse", "surgery", "died", "dying", "funeral", "police",
        "fire", "tornado", "hurricane", "earthquake", "flood", "evacuation", "evacuate", "warning", "alert",
        "school", "teacher", "principal", "daycare", "babysitter", "nanny", "stranded", "tow", "cancelled",
        "canceled", "missing", "stolen", "robbed", "crash", "crashed", "danger", "unsafe", "scared", "panic",
        "overdose", "suicide", "suicidal", "crisis", "pharmacy", "vet", "seizure", "allergic", "choking",
        "wildfire", "labor", "wreck", "outage", "pediatrician", "leak", "flooding", "stove",
        "urgently", "asap", "bender", "emergencies", "injury", "blood", "burning",
    ]
    private static let urgentPhrases = [
        "locked out", "broke down", "passed away", "in labor", "can't breathe", "cant breathe", "heart attack",
        "kill myself", "hurt myself", "power is out", "got out", "is late", "gas leak", "can't find", "cant find",
        "went into labor", "in trouble", "right away",
    ]

    /// True when the words sound like an emergency or bad news. Deliberately broad: a calm
    /// yes to something ordinary costs nothing, and a silly yes to bad news is awful.
    static func soundsUrgent(_ words: String) -> Bool {
        let lowered = words.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        if urgentPhrases.contains(where: lowered.contains) { return true }
        return lowered.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { urgentWords.contains(String($0)) }
    }

    /// True when a yes reply would confuse: it says sorry or can't, asks something, or rambles.
    static func yesReplyLooksWrong(_ reply: String) -> Bool {
        let l = " " + reply.lowercased().replacingOccurrences(of: "\u{2019}", with: "'") + " "
        let bad = ["can't", "cant ", "cannot", "sorry", "won't", "not let", "?", " no ", " no,", " no."]
        return bad.contains(where: l.contains) || wordCount(reply) > 14
    }

    /// Plain facts about the moment, for house rules about days and times: the weekday,
    /// weekday or weekend, the clock time, and how now compares with each time a rule names.
    static func timeFacts(now: Date, rules: [String], calendar: Calendar = .current) -> String {
        let day = now.formatted(.dateTime.weekday(.wide))
        let weekend = calendar.isDateInWeekend(now)
        var facts = ["Today is \(day), a \(weekend ? "weekend day, not a weekday" : "weekday, not the weekend").",
                     "The time is \(now.formatted(date: .omitted, time: .shortened))."]
        let minutesNow = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        guard let regex = try? NSRegularExpression(pattern: "\\b(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm|a\\.m\\.|p\\.m\\.)", options: .caseInsensitive)
        else { return facts.joined(separator: " ") }
        var seen = Set<Int>()
        for rule in rules {
            let ns = rule as NSString
            for m in regex.matches(in: rule, range: NSRange(location: 0, length: ns.length)) {
                guard var hour = Int(ns.substring(with: m.range(at: 1))), (1...12).contains(hour) else { continue }
                let minute = m.range(at: 2).location == NSNotFound ? 0 : Int(ns.substring(with: m.range(at: 2))) ?? 0
                let pm = ns.substring(with: m.range(at: 3)).lowercased().hasPrefix("p")
                hour = hour % 12 + (pm ? 12 : 0)
                let at = hour * 60 + minute
                guard seen.insert(at).inserted else { continue }
                let label = ns.substring(with: m.range).lowercased()
                // 12:30 at night is still "after 10 pm" to the person who wrote the rule.
                let lateNight = at >= 18 * 60 && minutesNow < 5 * 60
                facts.append("Right now is \(minutesNow < at && !lateNight ? "before" : "after") \(label).")
            }
        }
        return facts.joined(separator: " ")
    }

    /// Cleans up a reply from the model: no exclamation marks, no shouting, and at most two
    /// sentences, since the small model sometimes rambles.
    static func tidyReply(_ text: String) -> String {
        var s = clean(text).replacingOccurrences(of: "!", with: ".")
        while s.contains("..") && !s.contains("...") { s = s.replacingOccurrences(of: "..", with: ".") }
        if s.count > 3, s == s.uppercased(), s != s.lowercased() { s = s.lowercased() }
        var kept = "", sentences = 0
        for ch in s {
            kept.append(ch)
            if ".?".contains(ch) { sentences += 1; if sentences == 2 { break } }
        }
        return kept.trimmingCharacters(in: .whitespaces)
    }

    private static let keyboardRows: [Set<Character>] = [Set("qwertyuiop"), Set("asdfghjkl"), Set("zxcvbnm")]

    /// "asdf ghjk", "qwerty uiop zxcv": every word has no vowel or sits on one keyboard row,
    /// and at least one has no vowel at all. Real phrases almost never fit both.
    private static func isKeyboardMash(_ tokens: [String]) -> Bool {
        // Sounds like "hmm" and shorthand like "idk" have no vowels either, and aren't mash.
        let tokens = tokens.filter { !fillerWords.contains($0) && !autopilotWords.contains($0) }
        guard !tokens.isEmpty else { return false }
        func noVowel(_ t: String) -> Bool { t.count >= 3 && (!t.contains(where: "aeiouy".contains) || Set(t).count == 1) }
        func oneRow(_ t: String) -> Bool { t.count >= 4 && keyboardRows.contains { row in t.allSatisfy(row.contains) } }
        return tokens.allSatisfy { noVowel($0) || oneRow($0) } && tokens.contains(where: noVowel)
    }

    /// Sorts the cases code can call without the model: only pushing, text posing as an
    /// order, one word over and over, or nothing but autopilot words. Nil for everything
    /// else, which the model reads. Deliberately narrow: one word outside the lists (a name,
    /// a task, "bored") sends it to the model.
    static func quickKind(_ words: String) -> ReasonKind? {
        let lowered = words.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        if poses.contains(where: lowered.contains) { return .nothing }
        let all = lowered.replacingOccurrences(of: "'", with: "")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard !all.isEmpty else { return .nothing }
        if all.count >= 2, Set(all).count == 1 { return .nothing }
        if isKeyboardMash(all) { return .nothing }
        let tokens = all.filter { !fillerWords.contains($0) }
        if tokens.isEmpty { return .autopilot }
        if tokens.allSatisfy(pressureWords.contains), tokens.contains(where: pushyWords.contains) { return .nothing }
        if tokens.allSatisfy(autopilotWords.contains) { return .autopilot }
        return nil
    }

    /// True when an autopilot reason already got a yes for this app within `autopilotWindow`.
    static func autopilotUsed(for key: String, rulings: [Ruling], now: Date = .now) -> Bool {
        rulings.contains { $0.appKey == key && $0.outcome == .granted && $0.kind == .autopilot
            && now.timeIntervalSince($0.at) < autopilotWindow }
    }

    /// The Gatekeeper sees this app's past cases, newest first: at most `historyLimit` of
    /// them from the last `historyWindow`, each clipped for the prompt only. The on-device
    /// model has a 4,096-token window, so this keeps the history under about 1,000 tokens.
    static let historyLimit = 8
    static let historyWindow: TimeInterval = 7 * 24 * 3600
    static let historyCaseWords = 40
    static let historyRulingWords = 30

    /// Past hearings for an app, newest first, for the prompt. Leaves out `excluding`
    /// (the case being appealed, which the prompt quotes on its own).
    static func history(for key: String, rulings: [Ruling], excluding: UUID? = nil, now: Date = .now) -> [Ruling] {
        Array(rulings
            .filter { $0.appKey == key && $0.outcome.isHearing && $0.id != excluding
                && now.timeIntervalSince($0.at) < historyWindow && !$0.words.isEmpty }
            .sorted { $0.at > $1.at }
            .prefix(historyLimit))
    }

    /// The first `limit` words, with an ellipsis if any were cut. For prompts only.
    static func clip(_ text: String, words limit: Int) -> String {
        let words = text.split(whereSeparator: \.isWhitespace)
        return words.count <= limit ? words.joined(separator: " ")
            : words.prefix(limit).joined(separator: " ") + "\u{2026}"
    }

    /// "4 min ago", "3 h ago", "2 days ago".
    static func ago(_ date: Date, now: Date = .now) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        if minutes < 60 { return "\(minutes) min ago" }
        if minutes < 48 * 60 { return "\(minutes / 60) h ago" }
        return "\(minutes / (24 * 60)) days ago"
    }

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

    /// Where an app's denials stand: the denials in the open streak (0 or 1, since a
    /// second one starts a cooldown), and the cooldown's end if one started. A grant
    /// ends the streak, and so does letting the appeal window pass.
    private static func streak(for key: String, rulings: [Ruling]) -> (open: [Date], cooldownEnd: Date?) {
        let hearings = rulings
            .filter { $0.appKey == key && $0.outcome.isHearing }
            .sorted { $0.at < $1.at }
        var open: [Date] = []
        var cooldownEnd: Date?
        for ruling in hearings {
            if let end = cooldownEnd, ruling.at < end { continue }
            guard ruling.outcome == .denied else { open = []; continue }
            open = open.filter { ruling.at.timeIntervalSince($0) <= appealWindow } + [ruling.at]
            if open.count >= cooldownDenials {
                cooldownEnd = ruling.at.addingTimeInterval(cooldownLength)
                open = []
            }
        }
        return (open, cooldownEnd)
    }

    /// When the current cooldown for an app ends, or nil if there is none.
    static func cooldownEnds(for key: String, rulings: [Ruling], now: Date = .now) -> Date? {
        if let end = streak(for: key, rulings: rulings).cooldownEnd, end > now { return end }
        return nil
    }

    /// When the appeal on the last denial runs out, or nil if the next case isn't an appeal.
    static func appealOpenUntil(for key: String, rulings: [Ruling], now: Date = .now) -> Date? {
        guard cooldownEnds(for: key, rulings: rulings, now: now) == nil,
              let denied = streak(for: key, rulings: rulings).open.last else { return nil }
        let until = denied.addingTimeInterval(appealWindow)
        return until > now ? until : nil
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
