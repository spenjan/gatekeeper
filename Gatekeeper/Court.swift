import DeviceActivity
import Foundation
import ManagedSettings

/// One ask: code rules first, then the model, then code again for the yes.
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
    }

    /// What Okie says when it can't think (Apple Intelligence off, still downloading, or a
    /// failure). The person still said why, which is the point, so the answer is yes.
    static let cantThinkReply = "I can\u{2019}t think right now, so go ahead."

    static func hear(_ c: Case, now: Date = .now) async throws -> Outcome {
        let words = c.words.trimmingCharacters(in: .whitespacesAndNewlines)
        let rulings = SharedState.rulings

        if let until = Rules.cooldownEnds(for: c.key, rulings: rulings, now: now) {
            return .cooldown(until: until)
        }
        if Rules.wordCount(words) < Rules.minimumWords {
            return deny(c, words: words, reason: "Two words is plenty, but I need at least that.",
                        coaching: "Tip: tell Okie what you\u{2019}ll do.", counts: false)
        }
        if Rules.isRepeat(words, key: c.key, rulings: rulings, now: now) {
            return deny(c, words: words, reason: "You just told me that one. Same answer.",
                        coaching: "Tip: say who it\u{2019}s for or when you\u{2019}ll stop.", counts: false)
        }

        var appeal: Judge.Appeal?
        var appealed: UUID?
        if Rules.appealOpenUntil(for: c.key, rulings: rulings, now: now) != nil,
           let last = SharedState.lastRuling(for: c.key), last.outcome == .denied {
            appeal = Judge.Appeal(words: last.words, reason: last.reason)
            appealed = last.id
        }
        let history = Rules.history(for: c.key, rulings: rulings, excluding: appealed, now: now)
        let houseRules = Rules.houseRulesOn ? SharedState.customRules.map(\.text) : []
        let autopilotUsed = Rules.autopilotUsed(for: c.key, rulings: rulings, now: now)

        let verdict: AskAnswer
        do {
            verdict = try await Judge.ask(words: words, appName: c.appName,
                                          blockReason: SharedState.blockReason(for: c.key),
                                          appeal: appeal, history: history, rules: houseRules,
                                          autopilotUsed: autopilotUsed, now: now)
        } catch {
            // Okie can't think. Never a lock nobody can open: yes, for the shortest time.
            return try allow(c, words: words, minutes: Rules.autopilotMinutes, reply: cantThinkReply,
                             kind: nil, now: now)
        }

        // Okie sorted the reason and `Rules.allows` gave the answer, inside `Judge.ask`.
        if verdict.allow {
            return try allow(c, words: words, minutes: verdict.minutes, reply: Rules.sentence(verdict.reason),
                             kind: verdict.kind, now: now)
        }
        let coaching = verdict.whatWouldWork.trimmingCharacters(in: .whitespacesAndNewlines)
        return deny(c, words: words, reason: Rules.sentence(verdict.reason),
                    coaching: tip(coaching.isEmpty ? "tell Okie what you\u{2019}ll do and when you\u{2019}ll stop" : coaching),
                    kind: verdict.kind)
    }

    /// A yes: opens the app and writes it down. Okie offers the time:
    /// "Soccer schedule? Totally. Is 15 minutes good?"
    private static func allow(_ c: Case, words: String, minutes: Int, reply: String, kind: ReasonKind?,
                              now: Date) throws -> Outcome {
        let reason = reply + " Is \(minutes) minutes good?"
        if let token = c.token {
            try grant(token, key: c.key, appName: c.appName, minutes: minutes, reason: reason, now: now)
            SharedState.record(Ruling(appKey: c.key, appName: c.appName, words: words, outcome: .granted,
                                      reason: reason, minutes: minutes, at: now, kind: kind))
        }
        return .granted(minutes: minutes, reason: reason)
    }

    /// "Tip: tell Okie what you'll do and when you'll stop."
    static func tip(_ text: String) -> String {
        var t = Rules.sentence(text)
        if t.lowercased().hasPrefix("tip:") { return t }
        if let first = t.first { t = String(first).lowercased() + t.dropFirst() }
        return "Tip: " + t
    }

    /// After a yes, the person can pick a different time on the yes screen. They already
    /// said why, so nothing is asked again: the open time is replaced with the one picked.
    static func changeMinutes(_ c: Case, to picked: Int, now: Date = .now) throws {
        let minutes = Rules.snap(picked)
        guard let token = c.token else { return }
        var rulings = SharedState.rulings
        guard let i = rulings.lastIndex(where: { $0.appKey == c.key && $0.outcome == .granted }) else { return }
        try grant(token, key: c.key, appName: c.appName, minutes: minutes, reason: rulings[i].reason, now: now)
        rulings[i].minutes = minutes
        SharedState.rulings = rulings
    }

    // MARK: Loosening

    /// Asks about everything at once (turning Okie off, a free pass for everything) are
    /// written down under this key.
    static let gateKey = "gate"
    static let gateName = "Okie"

    /// Turning Okie off, taking apps out or changing a rule. Okie asks why and always says
    /// okay: saying it is the nudge, and the 60-second wait that follows is the brake.
    static func hearRelease(words raw: String, now: Date = .now) -> Outcome {
        let words = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let reason = "Okay. Thanks for telling me."
        SharedState.record(Ruling(appKey: gateKey, appName: gateName, words: words, outcome: .granted,
                                  reason: reason, at: now))
        return .granted(minutes: 0, reason: reason)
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

    /// Opens one app for `Rules.passMinutes`, no asking needed.
    static func usePass(for token: ApplicationToken, key: String, appName: String?, now: Date = .now) throws {
        let uses = SharedState.passUses
        guard Rules.passesLeft(uses, now: now) > 0 else { throw PassError.noneLeft(Rules.nextPassBack(uses, now: now)) }
        try grant(token, key: key, appName: appName, minutes: Rules.passMinutes, reason: passReason, now: now)
        try spendPass(appKey: key, now: now)
        SharedState.record(Ruling(appKey: key, appName: appName, words: "", outcome: .freePass,
                                  reason: passReason, minutes: Rules.passMinutes, at: now))
    }

    /// Opens everything Okie holds for `Rules.passMinutes`. The relock is scheduled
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
        if !selection.applicationTokens.isEmpty {
            events[DeviceActivityEvent.Name("used")] = DeviceActivityEvent(
                applications: selection.applicationTokens, threshold: DateComponents(minute: minutes),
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

    /// Writes down a no. `counts: false` is for asks turned away before Okie hears them
    /// (too short, or the same words again): they don't use up the second ask.
    private static func deny(_ c: Case, words: String, reason: String, coaching: String,
                             counts: Bool = true, kind: ReasonKind? = nil) -> Outcome {
        guard counts else { return .denied(reason: reason, coaching: coaching, cooldownUntil: nil) }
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
