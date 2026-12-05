import FamilyControls
import Foundation
import ManagedSettings
import Observation
import UserNotifications

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    var authorized = AuthorizationCenter.shared.authorizationStatus == .approved
    var onboarded = SharedState.onboarded
    var selection = SharedState.selection
    var enabled = SharedState.isEnabled
    var grants = SharedState.grants
    var rulings = SharedState.rulings
    var blockReasons = SharedState.blockReasons
    var passUses = SharedState.passUses
    var everythingPass = SharedState.everythingPass
    var customRules = SharedState.customRules
    /// Notifications are how the shield reaches Okie. False once someone turns them off.
    var notificationsOn = true
    var pending: AccessRequest?
    /// An app's own page asked for a free pass: the ask screen opens on that step.
    var askingForPass: GatedApp?
    /// Anything that makes Okie hold less (switching it off, taking apps out, a new
    /// reason for an app, changing a house rule) waits 60 seconds first, so it's never an
    /// impulse. Switching it off and taking apps out also ask you to say why first.
    /// Making Okie hold more is instant.
    enum Loosening {
        case turnOff
        case apps(FamilyActivitySelection)
        case reason(key: String, text: String)
        case rules([HouseRule])
    }

    /// A change that makes Okie hold less, waiting for you to say why.
    struct Release: Identifiable {
        let id = UUID()
        var change: Loosening
        /// The apps it would free, with their keys for looking up why they were blocked.
        var apps: [GatedApp]
        /// Set when the case is for rewriting or deleting one of your own rules.
        var rule: (old: String, new: String?)? = nil
        var isTurnOff: Bool {
            if case .turnOff = change { return true }
            return false
        }
    }

    /// Sheets over Home, shown one after another.
    enum Sheet: Identifiable {
        case reasons([GatedApp])
        case release(Release)
        case app(GatedApp)
        var id: String {
            switch self {
            case .app(let app): return "app.\(app.key)"
            case .reasons(let apps): return "reasons." + apps.map(\.key).joined(separator: ",")
            case .release(let r): return "release.\(r.id)"
            }
        }
    }
    private(set) var sheets: [Sheet] = []
    var sheet: Sheet? { sheets.first }
    func closeSheet() { if !sheets.isEmpty { sheets.removeFirst() } }
    static let looseningDelay: TimeInterval = 60
    private(set) var loosening: Loosening?
    private(set) var looseningAt: Date?
    var turningOffAt: Date? {
        if case .turnOff = loosening { return looseningAt }
        return nil
    }

    // MARK: Permissions

    func requestScreenTime() async -> String? {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
        } catch {
            authorized = AuthorizationCenter.shared.authorizationStatus == .approved
            return authorized ? nil : "Screen Time access wasn\u{2019}t allowed. Okie can\u{2019}t hold apps without it."
        }
        authorized = AuthorizationCenter.shared.authorizationStatus == .approved
        return nil
    }

    func requestNotifications() async -> Bool {
        let granted = (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        return granted
    }

    func notificationsAllowed() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus == .authorized
    }

    /// Re-reads whether notifications are allowed (Home shows a line when they're off).
    func checkNotifications() async {
        notificationsOn = await notificationsAllowed()
    }

    func finishOnboarding() {
        SharedState.onboarded = true
        onboarded = true
        refresh()
    }

    // MARK: Apps

    func saveSelection(_ new: FamilyActivitySelection) {
        let result = pickApps(new)
        if !result.needReasons.isEmpty { sheets.append(.reasons(result.needReasons)) }
        if let release = result.release { sheets.append(.release(release)) }
    }

    /// Applies a new pick from the app picker. Additions take effect now. Returns the
    /// new apps that still need a reason, and, when apps came out with Okie on, the
    /// change to say why for first (removals wait for it).
    func pickApps(_ picked: FamilyActivitySelection) -> (needReasons: [GatedApp], release: Release?) {
        let new = SharedState.appsOnly(picked)
        let old = selection
        let onlyAdds = new.applicationTokens.isSuperset(of: old.applicationTokens)
        let added = new.applicationTokens.subtracting(old.applicationTokens)
            .map(GatedApp.init(token:))
            .filter { SharedState.blockReason(for: $0.key) == nil }
            .sorted { $0.key < $1.key }
        let needReasons = onboarded ? added : []

        if onboarded, enabled, !onlyAdds {
            // Additions take effect now; removals wait until you've said why.
            var now = old
            now.applicationTokens.formUnion(new.applicationTokens)
            applySelection(now)
            let removed = old.applicationTokens.subtracting(new.applicationTokens)
                .map(GatedApp.init(token:)).sorted { $0.key < $1.key }
            return (needReasons, Release(change: .apps(new), apps: removed))
        }
        applySelection(new)
        return (needReasons, nil)
    }

    // MARK: Why each app is blocked

    func blockReason(for key: String) -> String? {
        blockReasons[key].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Saving a first reason is instant. Replacing one could make Okie easier on
    /// you, so it waits 60 seconds like any other loosening.
    func setReason(_ text: String, for key: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let old = blockReason(for: key), old != text, onboarded, enabled {
            loosen(.reason(key: key, text: text))
            return
        }
        storeReason(text, for: key)
    }

    private func storeReason(_ text: String, for key: String) {
        var map = SharedState.blockReasons
        map[key] = text
        SharedState.blockReasons = map
        blockReasons = map
    }

    /// Opens an app's details over Home.
    func showApp(_ app: GatedApp) {
        sheets.append(.app(app))
    }

    func editReason(for app: GatedApp) {
        sheets.append(.reasons([app]))
    }

    private func applySelection(_ new: FamilyActivitySelection) {
        selection = new
        SharedState.selection = new
        if !new.applicationTokens.isEmpty, !enabled {
            setEnabled(true)
        } else {
            refresh()
        }
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        if case .turnOff = loosening { cancelLoosening() }
        SharedState.isEnabled = on
        refresh()
    }

    /// Turning Okie off asks you to say why first. See `Release`.
    func requestTurnOff() {
        guard !sheets.contains(where: { if case .release(let r) = $0 { return r.isTurnOff } else { return false } })
        else { return }
        sheets.append(.release(Release(change: .turnOff, apps: gatedApps)))
    }

    /// You said why: now the wait starts.
    func startRelease(_ release: Release) {
        loosen(release.change)
    }

    func cancelTurnOff() { cancelLoosening() }

    private func loosen(_ change: Loosening, delay: TimeInterval = AppModel.looseningDelay) {
        loosening = change
        looseningAt = Date.now.addingTimeInterval(delay)
    }

    func cancelLoosening() {
        loosening = nil
        looseningAt = nil
    }

    /// Carries out a waiting loosening once its 60 seconds are up. True if it did.
    @discardableResult
    func settleLoosening(now: Date = .now) -> Bool {
        guard let change = loosening, let at = looseningAt, at <= now else { return false }
        cancelLoosening()
        switch change {
        case .turnOff:
            setEnabled(false)
        case .apps(let new):
            applySelection(new)
        case .reason(let key, let text):
            storeReason(text, for: key)
        case .rules(let rules):
            storeRules(rules)
        }
        return true
    }

    /// Re-reads shared state, prunes expired unlocks and re-applies the shield.
    func refresh() {
        if settleLoosening() { return }
        ShieldManager.apply()
        grants = SharedState.grants
        rulings = SharedState.rulings
        blockReasons = SharedState.blockReasons
        passUses = SharedState.passUses
        everythingPass = SharedState.everythingPass
        customRules = SharedState.customRules
        authorized = AuthorizationCenter.shared.authorizationStatus == .approved
        if let request = SharedState.pendingRequest, Date.now.timeIntervalSince(request.createdAt) < 600,
           request.transcript != nil {
            pending = request
        }
    }

    /// The apps Okie holds, in a stable order.
    var gatedApps: [GatedApp] {
        selection.applicationTokens.map(GatedApp.init(token:)).sorted { $0.key < $1.key }
    }

    func plead(for app: GatedApp) {
        guard let token = app.token else { return }
        let request = AccessRequest(token: token, createdAt: .now)
        SharedState.pendingRequest = request
        pending = request
    }

    func finishPleading() {
        SharedState.pendingRequest = nil
        pending = nil
        askingForPass = nil
    }

    func relock(_ grant: UnlockGrant) {
        Court.relock(grant)
        refresh()
    }

    func appName(for token: ApplicationToken) -> String? { SharedState.appName(for: token) }

    // MARK: Your own house rules

    /// Adding a rule makes Okie stricter, so it's instant.
    func addRule(_ text: String) {
        let text = Rules.clean(text)
        guard !text.isEmpty, customRules.count < Rules.customRuleLimit else { return }
        storeRules(customRules + [HouseRule(text: String(text.prefix(Rules.customRuleLength)))])
    }

    /// Rewrites (or with `text` nil, deletes) a rule. With Okie on, that asks you to say
    /// why and then waits 60 seconds: the returned change is to be shown first.
    func changeRule(_ rule: HouseRule, to text: String?) -> Release? {
        let cleaned = text.map(Rules.clean).map { String($0.prefix(Rules.customRuleLength)) }
        if let cleaned, cleaned.isEmpty || cleaned == rule.text { return nil }
        var rules = customRules
        if let cleaned, let i = rules.firstIndex(where: { $0.id == rule.id }) {
            rules[i].text = cleaned
        } else {
            rules.removeAll { $0.id == rule.id }
        }
        guard onboarded, enabled else {
            storeRules(rules)
            return nil
        }
        return Release(change: .rules(rules), apps: gatedApps, rule: (rule.text, cleaned))
    }

    private func storeRules(_ rules: [HouseRule]) {
        SharedState.customRules = rules
        customRules = rules
    }

    // MARK: Free passes

    var passesLeft: Int { Rules.passesLeft(passUses) }
    var nextPassBack: Date? { Rules.nextPassBack(passUses) }

    /// The live free pass for everything, if one is running.
    var livePass: EverythingPass? {
        everythingPass.flatMap { $0.isLive() ? $0 : nil }
    }

    func usePass(for app: GatedApp) throws {
        guard let token = app.token else { return }
        try Court.usePass(for: token, key: app.key, appName: app.knownName)
        refresh()
    }

    func usePassForEverything() throws {
        try Court.usePassForEverything()
        refresh()
    }

    func endEverythingPass() {
        Court.endEverythingPass()
        refresh()
    }

    /// "2 free passes left." or when the next one comes back.
    var passSummary: String {
        let left = passesLeft
        if left == 0 {
            if let back = nextPassBack { return "No free passes left. The next one comes back \(back.dayAndTime)." }
            return "No free passes left."
        }
        return left == 1 ? "1 free pass left." : "\(left) free passes left."
    }

    func grant(for token: ApplicationToken) -> UnlockGrant? {
        grants.first { $0.token == token && $0.isLive() }
    }

    // MARK: Today

    struct Record { var granted = 0, denied = 0, walkedAway = 0 }

    enum Period: String, CaseIterable, Identifiable {
        case today = "Today", yesterday = "Yesterday", week = "Last 7 days", month = "Last 30 days"
        var id: Self { self }

        func range(now: Date = .now, calendar: Calendar = .current) -> Range<Date> {
            let startOfToday = calendar.startOfDay(for: now)
            let far = Date.distantFuture
            switch self {
            case .today: return startOfToday..<far
            case .yesterday: return calendar.date(byAdding: .day, value: -1, to: startOfToday)!..<startOfToday
            case .week: return calendar.date(byAdding: .day, value: -6, to: startOfToday)!..<far
            case .month: return calendar.date(byAdding: .day, value: -29, to: startOfToday)!..<far
            }
        }
    }

    func record(for period: Period) -> Record {
        let range = period.range()
        var r = Record()
        for ruling in rulings where range.contains(ruling.at) {
            switch ruling.outcome {
            case .granted: r.granted += 1
            case .denied: r.denied += 1
            case .walkedAway: r.walkedAway += 1
            case .freePass: break
            }
        }
        return r
    }
}
