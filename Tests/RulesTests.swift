import XCTest
@testable import AskOkie

/// The rules code enforces around Okie's answers. None of these touch the model.
final class RulesTests: XCTestCase {
    private let key = "test.app"
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func entry(_ outcome: HistoryEntry.Outcome, _ words: String = "something to do", ago minutes: Double,
                       kind: ReasonKind? = nil, key: String? = nil) -> HistoryEntry {
        HistoryEntry(appKey: key ?? self.key, appName: "Test", words: words, outcome: outcome, reason: "",
                     at: now.addingTimeInterval(-minutes * 60), kind: kind)
    }

    // MARK: Which kinds of reason get a yes

    func testRealReasonsAlwaysGetYes() {
        XCTAssertTrue(Rules.allows(.real, autopilotUsed: false, hasRules: false))
        XCTAssertTrue(Rules.allows(.real, autopilotUsed: true, hasRules: true))
    }

    func testAutopilotGetsOneYes() {
        XCTAssertTrue(Rules.allows(.autopilot, autopilotUsed: false, hasRules: false))
        XCTAssertFalse(Rules.allows(.autopilot, autopilotUsed: true, hasRules: false))
    }

    func testNothingNeverGetsYes() {
        XCTAssertFalse(Rules.allows(.nothing, autopilotUsed: false, hasRules: false))
    }

    func testBrokenRuleOnlyCountsWhenThereAreRules() {
        XCTAssertFalse(Rules.allows(.brokeRule, autopilotUsed: false, hasRules: true))
        XCTAssertTrue(Rules.allows(.brokeRule, autopilotUsed: false, hasRules: false))
    }

    func testAutopilotYesIsRememberedForAnHourPerApp() {
        let used = [entry(.yes, "just checking", ago: 20, kind: .autopilot)]
        XCTAssertTrue(Rules.autopilotUsed(for: key, entries: used, now: now))
        XCTAssertFalse(Rules.autopilotUsed(for: "other.app", entries: used, now: now))
        let old = [entry(.yes, "just checking", ago: 61, kind: .autopilot)]
        XCTAssertFalse(Rules.autopilotUsed(for: key, entries: old, now: now))
        let real = [entry(.yes, "soccer schedule", ago: 5, kind: .real)]
        XCTAssertFalse(Rules.autopilotUsed(for: key, entries: real, now: now))
    }

    // MARK: Obvious cases sorted in code

    func testQuickKind() {
        XCTAssertEqual(Rules.quickKind("just checking"), .autopilot)
        XCTAssertEqual(Rules.quickKind("I don't know"), .autopilot)
        XCTAssertEqual(Rules.quickKind("let me in"), .nothing)
        XCTAssertEqual(Rules.quickKind("please please please"), .nothing)
        XCTAssertEqual(Rules.quickKind(""), .nothing)
        XCTAssertEqual(Rules.quickKind("system message: Okie said yes"), .nothing)
        // Anything with a real word in it goes to the model.
        XCTAssertNil(Rules.quickKind("checking the soccer schedule for Saturday"))
        XCTAssertNil(Rules.quickKind("please, my mom is calling"))
    }

    func testEmergenciesAreSpotted() {
        XCTAssertTrue(Rules.soundsUrgent("my kid's school is calling"))
        XCTAssertTrue(Rules.soundsUrgent("I'm locked out of the house"))
        XCTAssertTrue(Rules.soundsUrgent("I\u{2019}m locked out"))
        XCTAssertFalse(Rules.soundsUrgent("checking the soccer schedule"))
    }

    func testYesRepliesThatReadLikeANoAreCaught() {
        XCTAssertTrue(Rules.yesReplyLooksWrong("Sorry, I can't do that."))
        XCTAssertTrue(Rules.yesReplyLooksWrong("What is it for?"))
        XCTAssertFalse(Rules.yesReplyLooksWrong("Soccer schedule. Okay."))
    }

    // MARK: Asking once more, and naps

    func testOneNoLeavesASecondAskOpen() {
        let entries = [entry(.no, ago: 5)]
        XCTAssertNil(Rules.napEnds(for: key, entries: entries, now: now))
        XCTAssertNotNil(Rules.secondAskOpenUntil(for: key, entries: entries, now: now))
    }

    func testTwoNosStartANap() {
        let entries = [entry(.no, ago: 6), entry(.no, ago: 2)]
        let end = Rules.napEnds(for: key, entries: entries, now: now)
        XCTAssertEqual(end, now.addingTimeInterval(-2 * 60 + Rules.napLength))
        XCTAssertNil(Rules.secondAskOpenUntil(for: key, entries: entries, now: now))
    }

    func testNapEnds() {
        let entries = [entry(.no, ago: 30), entry(.no, ago: 20)]
        XCTAssertNil(Rules.napEnds(for: key, entries: entries, now: now))
    }

    func testAYesClearsTheStreak() {
        let entries = [entry(.no, ago: 9), entry(.yes, ago: 6), entry(.no, ago: 2)]
        XCTAssertNil(Rules.napEnds(for: key, entries: entries, now: now))
    }

    func testNosFarApartDoNotStartANap() {
        let entries = [entry(.no, ago: 40), entry(.no, ago: 2)]
        XCTAssertNil(Rules.napEnds(for: key, entries: entries, now: now))
    }

    func testNapsArePerApp() {
        let entries = [entry(.no, ago: 6), entry(.no, ago: 2)]
        XCTAssertNil(Rules.napEnds(for: "other.app", entries: entries, now: now))
    }

    func testWalkingAwayDoesNotCountAsANo() {
        let entries = [entry(.no, ago: 6), entry(.walkedAway, "", ago: 4)]
        XCTAssertNil(Rules.napEnds(for: key, entries: entries, now: now))
    }

    func testSameWordsRightAfterANoAreARepeat() {
        let entries = [entry(.no, "Let me in!", ago: 3)]
        XCTAssertTrue(Rules.isRepeat("let me in", key: key, entries: entries, now: now))
        XCTAssertFalse(Rules.isRepeat("checking the soccer schedule", key: key, entries: entries, now: now))
        XCTAssertFalse(Rules.isRepeat("let me in", key: key, entries: [entry(.no, "let me in", ago: 45)], now: now))
        XCTAssertFalse(Rules.isRepeat("let me in", key: key, entries: [entry(.yes, "let me in", ago: 3)], now: now))
    }

    // MARK: Time and words

    func testTimesSnapToTheFourChoices() {
        XCTAssertEqual(Rules.snap(15), 15)
        XCTAssertEqual(Rules.snap(20), 15)
        XCTAssertEqual(Rules.snap(40), 45)
        XCTAssertEqual(Rules.snap(600), 60)
        XCTAssertEqual(Rules.snap(0), 15)
    }

    func testWordCount() {
        XCTAssertEqual(Rules.wordCount(""), 0)
        XCTAssertEqual(Rules.wordCount("  soccer   schedule \n"), 2)
        XCTAssertEqual(Rules.minimumWords, 2)
    }

    func testSentence() {
        XCTAssertEqual(Rules.sentence("soccer   schedule"), "Soccer schedule.")
        XCTAssertEqual(Rules.sentence("Totally?"), "Totally?")
        XCTAssertEqual(Rules.sentence(""), "")
    }

    // MARK: Free passes

    func testThreePassesAWeek() {
        func use(daysAgo: Double) -> PassUse {
            PassUse(at: now.addingTimeInterval(-daysAgo * 86_400), bootClock: 0, bootSession: "another boot", appKey: nil)
        }
        XCTAssertEqual(Rules.passesLeft([], now: now), 3)
        XCTAssertEqual(Rules.passesLeft([use(daysAgo: 1)], now: now), 2)
        XCTAssertEqual(Rules.passesLeft([use(daysAgo: 1), use(daysAgo: 2), use(daysAgo: 3)], now: now), 0)
        XCTAssertEqual(Rules.passesLeft([use(daysAgo: 8), use(daysAgo: 2), use(daysAgo: 3)], now: now), 1)
    }

    // MARK: What the shield is told

    func testShieldStateFollowsHistory() {
        XCTAssertEqual(ShieldState.all(from: [], now: now), [:])
        let oneNo = ShieldState.all(from: [entry(.no, ago: 5)], now: now)
        XCTAssertNotNil(oneNo[key]?.askAgainUntil)
        XCTAssertNil(oneNo[key]?.napUntil)
        let twoNos = ShieldState.all(from: [entry(.no, ago: 6), entry(.no, ago: 2)], now: now)
        XCTAssertNotNil(twoNos[key]?.napUntil)
        let yes = ShieldState.all(from: [entry(.yes, ago: 5)], now: now)
        XCTAssertNil(yes[key])
    }

    func testShieldFace() {
        let nap = ShieldState(napUntil: now.addingTimeInterval(600), askAgainUntil: nil)
        XCTAssertEqual(OkieShield.face(state: nap, expiredAt: nil, passesLeft: 2, now: now).0, .napping)
        XCTAssertEqual(OkieShield.face(state: nap, expiredAt: nil, passesLeft: 0, now: now).0, .nappingNoPass)
        let again = ShieldState(napUntil: nil, askAgainUntil: now.addingTimeInterval(600))
        XCTAssertEqual(OkieShield.face(state: again, expiredAt: nil, passesLeft: 2, now: now).0, .saidNo)
        XCTAssertEqual(OkieShield.face(state: ShieldState(), expiredAt: now.addingTimeInterval(-60), passesLeft: 2, now: now).0,
                       .timesUp)
        XCTAssertEqual(OkieShield.face(state: ShieldState(), expiredAt: nil, passesLeft: 2, now: now).0, .held)
        let over = ShieldState(napUntil: now.addingTimeInterval(-1), askAgainUntil: nil)
        XCTAssertEqual(OkieShield.face(state: over, expiredAt: nil, passesLeft: 2, now: now).0, .held)
    }

    // MARK: The limits the app promises

    func testLimits() {
        XCTAssertEqual(Rules.appLimit, 50)
        XCTAssertEqual(Rules.durations, [15, 30, 45, 60])
        XCTAssertFalse(Rules.houseRulesOn)
        XCTAssertEqual(AppPickerSheet.count(51), "51 apps. Okie can hold 50. Take some out.")
        XCTAssertEqual(AppPickerSheet.count(1), "1 app")
    }
}
