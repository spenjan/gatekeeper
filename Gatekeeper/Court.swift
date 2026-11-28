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
            return deny(c, words: words, reason: "That\u{2019}s too short to judge.",
                        coaching: "Say what you need to do and why it can\u{2019}t wait.")
        }
        if !c.practice, Rules.isRepeat(words, key: c.key, rulings: rulings, now: now) {
            return deny(c, words: words, reason: "Same case, same ruling.",
                        coaching: "Add who it\u{2019}s for or when it\u{2019}s due.")
        }

        var appeal: Judge.Appeal?
        if !c.practice, let last = SharedState.lastRuling(for: c.key), last.outcome == .denied,
           now.timeIntervalSince(last.at) < 600 {
            appeal = Judge.Appeal(words: last.words, reason: last.reason)
        }

        let verdict: GateVerdict
        do {
            verdict = try await Judge.ask(words: words, appName: c.appName, appeal: appeal,
                                          strictness: SharedState.strictness, now: now)
        } catch let error as LanguageModelSession.GenerationError {
            if case .guardrailViolation = error {
                return deny(c, words: words, reason: "I can\u{2019}t rule on that one.",
                            coaching: "Try saying what you need in plain words.")
            }
            throw error
        }

        if verdict.allow {
            let minutes = Rules.snap(verdict.minutes)
            let reason = Rules.clean(verdict.reason)
            if !c.practice, let token = c.token {
                try grant(token, key: c.key, appName: c.appName, minutes: minutes, reason: reason, now: now)
                SharedState.record(Ruling(appKey: c.key, appName: c.appName, words: words, outcome: .granted,
                                          reason: reason, minutes: minutes, at: now))
            }
            return .granted(minutes: minutes, reason: reason)
        }
        let coaching = verdict.whatWouldWork.trimmingCharacters(in: .whitespacesAndNewlines)
        return deny(c, words: words, reason: Rules.clean(verdict.reason),
                    coaching: coaching.isEmpty ? "Tell me what you\u{2019}ll do and who it\u{2019}s for." : Rules.clean(coaching))
    }

    private static func deny(_ c: Case, words: String, reason: String, coaching: String) -> Outcome {
        guard !c.practice else { return .denied(reason: reason, coaching: coaching, cooldownUntil: nil) }
        SharedState.record(Ruling(appKey: c.key, appName: c.appName, words: words, outcome: .denied, reason: reason))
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
