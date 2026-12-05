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
    var sites = SharedState.blockedSites
    var pending: AccessRequest?
    /// Anything that makes the gate weaker (switching it off, taking apps out, a new
    /// reason for blocking, changing a house rule) waits 60 seconds first, so it's never an impulse.
    /// Switching it off and taking apps out also take a case the judge accepts.
    /// Making the gate stronger is instant.
    enum Loosening {
        case turnOff
        case apps(FamilyActivitySelection)
        case sites([String])
        case reason(key: String, text: String)
        case rules([HouseRule])
    }

    /// A case to turn the gate off or take apps out, waiting to be heard.
    struct Release: Identifiable {
        let id = UUID()
        var change: Loosening
        /// The apps it would free, with their keys for looking up why they were blocked.
        var apps: [GatedApp]
        var others: [String] = []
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
            return authorized ? nil : "Screen Time access wasn\u{2019}t granted. Gatekeeper can\u{2019}t put a gate on apps without it."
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
    /// new apps that still need a reason, and, when apps came out with Okie on, the case
    /// to hear first (removals wait for it).
    func pickApps(_ new: FamilyActivitySelection) -> (needReasons: [GatedApp], release: Release?) {
        let old = selection
        let onlyAdds = new.applicationTokens.isSuperset(of: old.applicationTokens)
            && new.categoryTokens.isSuperset(of: old.categoryTokens)
            && new.webDomainTokens.isSuperset(of: old.webDomainTokens)
        let added = new.applicationTokens.subtracting(old.applicationTokens)
            .map(GatedApp.init(token:))
            .filter { SharedState.blockReason(for: $0.key) == nil }
            .sorted { $0.key < $1.key }
        let needReasons = onboarded ? added : []

        if onboarded, enabled, !onlyAdds {
            // Additions take effect now; removals need a case, then wait.
            var now = old
            now.applicationTokens.formUnion(new.applicationTokens)
            now.categoryTokens.formUnion(new.categoryTokens)
            now.webDomainTokens.formUnion(new.webDomainTokens)
            applySelection(now)
            let removed = old.applicationTokens.subtracting(new.applicationTokens)
                .map(GatedApp.init(token:)).sorted { $0.key < $1.key }
            var others: [String] = []
            let categories = old.categoryTokens.subtracting(new.categoryTokens).count
            let sites = old.webDomainTokens.subtracting(new.webDomainTokens).count
            if categories > 0 { others.append(categories == 1 ? "a category" : "\(categories) categories") }
            if sites > 0 { others.append(sites == 1 ? "a website" : "\(sites) websites") }
            return (needReasons, Release(change: .apps(new), apps: removed, others: others))
        }
        applySelection(new)
        return (needReasons, nil)
    }

    /// Sites by name. Adding is instant; taking one out takes a case, like an app.
    func saveSites(_ new: [String]) {
        if let release = pickSites(new) { sheets.append(.release(release)) }
    }

    /// Like `pickApps`: additions now, and the case to hear when sites came out with Okie on.
    func pickSites(_ new: [String]) -> Release? {
        let old = sites
        let removed = old.filter { !new.contains($0) }
        if onboarded, enabled, !removed.isEmpty {
            applySites(old + new.filter { !old.contains($0) })
            return Release(change: .sites(new), apps: [], others: removed)
        }
        applySites(new)
        return nil
    }

    private func applySites(_ new: [String]) {
        sites = new
        SharedState.blockedSites = new
        if !new.isEmpty, !enabled {
            setEnabled(true)
        } else {
            refresh()
        }
    }

    // MARK: Why each app is blocked

    func blockReason(for key: String) -> String? {
        blockReasons[key].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Saving a first reason is instant. Replacing one could make the judge easier on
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
        if !new.applicationTokens.isEmpty || !new.categoryTokens.isEmpty, !enabled {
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

    /// Turning the gate off takes a case first. See `Release`.
    func requestTurnOff() {
        guard !sheets.contains(where: { if case .release(let r) = $0 { return r.isTurnOff } else { return false } })
        else { return }
        sheets.append(.release(Release(change: .turnOff, apps: gatedApps)))
    }

    /// The judge accepted the case (or couldn't run): now the wait starts.
    func startRelease(_ release: Release, judged: Bool) {
        loosen(release.change, delay: judged ? Self.looseningDelay : Rules.unjudgedLooseningDelay)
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
        case .sites(let new):
            applySites(new)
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
        sites = SharedState.blockedSites
        authorized = AuthorizationCenter.shared.authorizationStatus == .approved
        if let request = SharedState.pendingRequest, Date.now.timeIntervalSince(request.createdAt) < 600,
           request.transcript != nil {
            pending = request
        }
    }

    /// Apps behind the gate, in a stable order.
    var gatedApps: [GatedApp] {
        if let standIns { return standIns }
        return selection.applicationTokens.map(GatedApp.init(token:)).sorted { $0.key < $1.key }
    }

    /// Screenshot mode only: stand-in apps shown instead of the Screen Time selection.
    var standIns: [GatedApp]?
    /// Screenshot mode only: a plead screen shown for a stand-in app.
    var standInPlea: StandInPlea?

    struct StandInPlea: Identifiable {
        var app: GatedApp
        var transcript: String?
        var step: AskView.Step
        var id: String { app.key }
    }

    func plead(for app: GatedApp) {
        guard let token = app.token else {
            standInPlea = StandInPlea(app: app, transcript: nil, step: .asking)
            return
        }
        let request = AccessRequest(token: token, createdAt: .now)
        SharedState.pendingRequest = request
        pending = request
    }

    func finishPleading() {
        SharedState.pendingRequest = nil
        pending = nil
        standInPlea = nil
    }

    func relock(_ grant: UnlockGrant) {
        Court.relock(grant)
        refresh()
    }

    func appName(for token: ApplicationToken) -> String? { SharedState.appName(for: token) }

    // MARK: Your own house rules

    /// Adding a rule makes the gate stricter, so it's instant.
    func addRule(_ text: String) {
        let text = Rules.clean(text)
        guard !text.isEmpty, customRules.count < Rules.customRuleLimit else { return }
        storeRules(customRules + [HouseRule(text: String(text.prefix(Rules.customRuleLength)))])
    }

    /// Rewrites (or with `text` nil, deletes) a rule. With the gate on, that takes a case
    /// the judge accepts and then 60 seconds: the returned case is to be heard first.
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
