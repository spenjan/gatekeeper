import DeviceActivity
import Foundation
import FoundationModels
import ManagedSettings

/// One hearing: code rules first, then the model, then code again for the grant.
/// Used by both the banner reply (in the background) and the in-app plead screen.
@MainActor
enum Court {
    enum Outcome: Equatable {
        case granted(minutes: Int, reason: String)
        /// `cooldownUntil` is set when this denial started a cooldown.
        case denied(reason: String, coaching: String, cooldownUntil: Date?)
        case cooldown(until: Date)
    }

    struct Case {
        var words: String
        var token: ApplicationToken?
        var key: String
        var appName: String?
        var practice: Bool { key == PleadNotifications.practiceKey }
    }

    static func hear(_ c: Case, now: Date = .now) async throws -> Outcome {
        let words = c.words.trimmingCharacters(in: .whitespacesAndNewlines)
        let rulings = SharedState.rulings

        if !c.practice, let until = Rules.cooldownEnds(for: c.key, rulings: rulings, now: now) {
            return .cooldown(until: until)
        }
        if Rules.wordCount(words) < Rules.minimumWords {
            return deny(c, words: words, reason: "Two words is plenty, but I need at least that.",
                        coaching: "Tip: tell Okie what you\u{2019}ll do.", counts: false)
        }
        if !c.practice, Rules.isRepeat(words, key: c.key, rulings: rulings, now: now) {
            return deny(c, words: words, reason: "You just told me that one. Same answer.",
                        coaching: "Tip: say who it\u{2019}s for or when you\u{2019}ll stop.", counts: false)
        }

        var appeal: Judge.Appeal?
        var appealed: UUID?
        if !c.practice, Rules.appealOpenUntil(for: c.key, rulings: rulings, now: now) != nil,
           let last = SharedState.lastRuling(for: c.key), last.outcome == .denied {
            appeal = Judge.Appeal(words: last.words, reason: last.reason)
            appealed = last.id
        }
        let history = c.practice ? [] : Rules.history(for: c.key, rulings: rulings, excluding: appealed, now: now)

        let houseRules = c.practice ? [] : SharedState.customRules.map(\.text)
        let autopilotUsed = !c.practice && Rules.autopilotUsed(for: c.key, rulings: rulings, now: now)

        let verdict: AskVerdict
        do {
            verdict = try await Judge.ask(words: words, appName: c.appName,
                                          blockReason: c.practice ? nil : SharedState.blockReason(for: c.key),
                                          appeal: appeal, history: history, rules: houseRules,
                                          autopilotUsed: autopilotUsed, now: now)
        } catch let error as LanguageModelSession.GenerationError {
            if case .guardrailViolation = error {
                return deny(c, words: words, reason: "I can\u{2019}t answer that one.",
                            coaching: "Tip: say what you need in plain words.")
            }
            throw error
        }

        // Okie sorted the reason; the table in `Rules` says whether that kind is a yes.
        let kind = verdict.kind.shared
        if Rules.allows(kind, autopilotUsed: autopilotUsed, hasRules: !houseRules.isEmpty) {
            let minutes = kind == .autopilot ? Rules.autopilotMinutes : Rules.snap(verdict.minutes)
            // Okie offers the time: "Soccer schedule? Totally. Is 15 minutes good?"
            let reason = Rules.sentence(verdict.reason) + " Is \(minutes) minutes good?"
            if !c.practice, let token = c.token {
                try grant(token, key: c.key, appName: c.appName, minutes: minutes, reason: reason, now: now)
                SharedState.record(Ruling(appKey: c.key, appName: c.appName, words: words, outcome: .granted,
                                          reason: reason, minutes: minutes, at: now, kind: kind))
            }
            return .granted(minutes: minutes, reason: reason)
        }
        let coaching = verdict.whatWouldWork.trimmingCharacters(in: .whitespacesAndNewlines)
        return deny(c, words: words, reason: Rules.sentence(verdict.reason),
                    coaching: tip(coaching.isEmpty ? "tell Okie what you\u{2019}ll do and when you\u{2019}ll stop" : coaching),
                    kind: kind)
    }

    /// "Tip: tell Okie what you'll do and when you'll stop."
    static func tip(_ text: String) -> String {
        var t = Rules.sentence(text)
        if t.lowercased().hasPrefix("tip:") { return t }
        if let first = t.first { t = String(first).lowercased() + t.dropFirst() }
        return "Tip: " + t
    }

    struct Longer {
        var allowed: Bool
        var minutes: Int
        var reply: String
    }

    /// "I need longer": a second, quick ask for more time. A yes replaces the open time
    /// with the longer one; a no keeps what Okie already offered.
    static func hearLonger(_ c: Case, minutes wanted: Int, offered: Int, now: Date = .now) async throws -> Longer {
        let words = c.words.trimmingCharacters(in: .whitespacesAndNewlines)
        let wanted = Rules.snap(wanted)
        guard wanted > offered else { return Longer(allowed: false, minutes: offered, reply: "\(offered) it is.") }
        if Rules.wordCount(words) < Rules.minimumWords {
            return Longer(allowed: false, minutes: offered, reply: "Tell me what the extra time is for. \(offered) for now.")
        }
        let verdict = try await Judge.askLonger(words: words, appName: c.appName, offered: offered,
                                                wanted: wanted, now: now)
        let reply = Rules.sentence(verdict.reason)
        guard verdict.allow else { return Longer(allowed: false, minutes: offered, reply: reply) }
        if !c.practice, let token = c.token {
            try grant(token, key: c.key, appName: c.appName, minutes: wanted, reason: reply, now: now)
            var rulings = SharedState.rulings
            if let i = rulings.lastIndex(where: { $0.appKey == c.key && $0.outcome == .granted }) {
                rulings[i].minutes = wanted
                SharedState.rulings = rulings
            }
        }
        return Longer(allowed: true, minutes: wanted, reply: reply)
    }

    // MARK: Releases

    /// Rulings about the whole gate are filed under this key, with their own cooldown.
    static let gateKey = "gate"
    static let gateName = "The gate"

    /// A case for turning the gate off or taking apps out. Same code rules as an unlock
    /// (length, repeats, cooldowns); a grant here only starts the 60-second wait.
    static func hearRelease(words raw: String, release: Judge.Release, appKeys: [String],
                            now: Date = .now) async throws -> Outcome {
        let words = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = Case(words: words, token: nil, key: gateKey, appName: gateName)
        let rulings = SharedState.rulings
        if let until = Rules.cooldownEnds(for: gateKey, rulings: rulings, now: now) {
            return .cooldown(until: until)
        }
        if Rules.wordCount(words) < Rules.minimumWords {
            return deny(c, words: words, reason: "I need a few more words than that.",
                        coaching: release.fallbackCoaching, counts: false)
        }
        if Rules.isRepeat(words, key: gateKey, rulings: rulings, now: now) {
            return deny(c, words: words, reason: "You just told me that one. Same answer.",
                        coaching: "Say what\u{2019}s different now.", counts: false)
        }

        let all = SharedState.blockReasons
        let names = appNames()
        let reasons = appKeys.compactMap { key -> (app: String, reason: String)? in
            guard let reason = all[key], !reason.isEmpty else { return nil }
            return (names[key] ?? "An app", reason)
        }

        let verdict: GateVerdict
        do {
            verdict = try await Judge.askRelease(words: words, release: release, reasons: reasons,
                                                 rules: rulesInForce(besides: release), now: now)
        } catch let error as LanguageModelSession.GenerationError {
            if case .guardrailViolation = error {
                return deny(c, words: words, reason: "I can\u{2019}t answer that one.",
                            coaching: "Tip: say what you need in plain words.")
            }
            throw error
        }
        if verdict.allow {
            let reason = Rules.sentence(verdict.reason)
            SharedState.record(Ruling(appKey: gateKey, appName: gateName, words: words, outcome: .granted,
                                      reason: reason, at: now))
            return .granted(minutes: 0, reason: reason)
        }
        let coaching = verdict.whatWouldWork.trimmingCharacters(in: .whitespacesAndNewlines)
        return deny(c, words: words, reason: Rules.sentence(verdict.reason),
                    coaching: coaching.isEmpty ? release.fallbackCoaching : Rules.sentence(coaching))
    }

    /// The user's house rules, minus the one this case is about.
    private static func rulesInForce(besides release: Judge.Release) -> [String] {
        let texts = SharedState.customRules.map(\.text)
        guard case .changeRule(let old, _) = release else { return texts }
        return texts.filter { $0 != old }
    }

    /// App names the shield has seen, keyed by app key.
    private static func appNames() -> [String: String] {
        var map: [String: String] = [:]
        for token in SharedState.selection.applicationTokens {
            if let key = SharedState.key(for: token), let name = SharedState.appName(for: token) { map[key] = name }
        }
        return map
    }

    // MARK: Free passes

    enum PassError: LocalizedError {
        case noneLeft(Date?)
        var errorDescription: String? {
            switch self {
            case .noneLeft(let back):
                if let back { return "No free passes left. The next one comes back \(back.dayAndTime)." }
                return "No free passes left."
            }
        }
    }

    static let passReason = "Free pass"

    private static func spendPass(appKey: String?, now: Date) throws {
        let uses = SharedState.passUses
        guard Rules.passesLeft(uses, now: now) > 0 else { throw PassError.noneLeft(Rules.nextPassBack(uses, now: now)) }
        // Keep only what can still count, so the list never grows.
        let kept = Rules.spentPasses(uses, now: now)
        SharedState.passUses = kept + [PassUse(at: now, bootClock: BootClock.now, bootSession: BootClock.session,
                                               appKey: appKey)]
    }

    /// Opens one app for `Rules.passMinutes`, no case needed.
    static func usePass(for token: ApplicationToken, key: String, appName: String?, now: Date = .now) throws {
        let uses = SharedState.passUses
        guard Rules.passesLeft(uses, now: now) > 0 else { throw PassError.noneLeft(Rules.nextPassBack(uses, now: now)) }
        try grant(token, key: key, appName: appName, minutes: Rules.passMinutes, reason: passReason, now: now)
        try spendPass(appKey: key, now: now)
        SharedState.record(Ruling(appKey: key, appName: appName, words: "", outcome: .freePass,
                                  reason: passReason, minutes: Rules.passMinutes, at: now))
    }

    /// Opens everything behind the gate for `Rules.passMinutes`. The relock is scheduled
    /// before the shield lifts, with a usage cap as a backstop against clock changes.
    static func usePassForEverything(now: Date = .now) throws {
        let uses = SharedState.passUses
        guard Rules.passesLeft(uses, now: now) > 0 else { throw PassError.noneLeft(Rules.nextPassBack(uses, now: now)) }
        let minutes = Rules.passMinutes
        let pass = EverythingPass(minutes: minutes, granted: now,
                                  expires: now.addingTimeInterval(TimeInterval(minutes * 60)),
                                  bootClockAtGrant: BootClock.now)
        let parts: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        let calendar = Calendar.current
        let schedule = DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(parts, from: now),
            intervalEnd: calendar.dateComponents(parts, from: pass.expires),
            repeats: false,
            warningTime: DateComponents(minute: Rules.warningMinutes)
        )
        let center = DeviceActivityCenter()
        if let old = SharedState.everythingPass {
            center.stopMonitoring([DeviceActivityName("pass.\(old.id.uuidString)")])
        }
        let selection = SharedState.selection
        var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
        if !selection.applicationTokens.isEmpty || !selection.categoryTokens.isEmpty || !selection.webDomainTokens.isEmpty {
            events[DeviceActivityEvent.Name("used")] = DeviceActivityEvent(
                applications: selection.applicationTokens, categories: selection.categoryTokens,
                webDomains: selection.webDomainTokens, threshold: DateComponents(minute: minutes),
                includesPastActivity: false)
        }
        try center.startMonitoring(DeviceActivityName("pass.\(pass.id.uuidString)"), during: schedule, events: events)
        try spendPass(appKey: nil, now: now)
        SharedState.everythingPass = pass
        SharedState.record(Ruling(appKey: gateKey, appName: "Everything", words: "", outcome: .freePass,
                                  reason: passReason, minutes: minutes, at: now))
        ShieldManager.apply(now: now)
    }

    static func endEverythingPass() {
        guard let pass = SharedState.everythingPass else { return }
        DeviceActivityCenter().stopMonitoring([DeviceActivityName("pass.\(pass.id.uuidString)")])
        ShieldManager.apply(ending: pass.id)
    }

    /// Records a denial. `counts: false` is for cases turned away before the Gatekeeper
    /// hears them (too short, or the same words again): they don't use up the appeal.
    private static func deny(_ c: Case, words: String, reason: String, coaching: String,
                             counts: Bool = true, kind: ReasonKind? = nil) -> Outcome {
        guard !c.practice, counts else { return .denied(reason: reason, coaching: coaching, cooldownUntil: nil) }
        SharedState.record(Ruling(appKey: c.key, appName: c.appName, words: words, outcome: .denied, reason: reason, kind: kind))
        let until = Rules.cooldownEnds(for: c.key, rulings: SharedState.rulings)
        return .denied(reason: reason, coaching: coaching, cooldownUntil: until)
    }

    /// Unlock rules: the relock (with its warning) is scheduled before the shield lifts,
    /// and each app has at most one live grant.
    static func grant(_ token: ApplicationToken, key: String, appName: String?, minutes: Int, reason: String,
                      now: Date = .now) throws {
        let grant = UnlockGrant(id: UUID(), token: token, appName: appName, reason: reason, minutes: minutes,
                                granted: now, expires: now.addingTimeInterval(TimeInterval(minutes * 60)),
                                bootClockAtGrant: BootClock.now)
        let parts: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        let calendar = Calendar.current
        let schedule = DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(parts, from: now),
            intervalEnd: calendar.dateComponents(parts, from: grant.expires),
            repeats: false,
            warningTime: DateComponents(minute: Rules.warningMinutes)
        )
        let center = DeviceActivityCenter()
        for old in SharedState.grants where old.token == token {
            center.stopMonitoring([DeviceActivityName("unlock.\(old.id.uuidString)")])
        }
        // Backstop that ignores the clock: after `minutes` of actual use, the monitor
        // re-checks the grant against the boot clock (see UnlockGrant.isLive).
        let usageCap = DeviceActivityEvent(applications: [token], threshold: DateComponents(minute: minutes),
                                           includesPastActivity: false)
        try center.startMonitoring(DeviceActivityName("unlock.\(grant.id.uuidString)"), during: schedule,
                                   events: [DeviceActivityEvent.Name("used"): usageCap])
        SharedState.grants = SharedState.grants.filter { $0.token != token } + [grant]
        ShieldManager.apply(now: now)
    }

    static func relock(_ grant: UnlockGrant) {
        DeviceActivityCenter().stopMonitoring([DeviceActivityName("unlock.\(grant.id.uuidString)")])
        ShieldManager.apply(ending: grant.id)
    }
}
