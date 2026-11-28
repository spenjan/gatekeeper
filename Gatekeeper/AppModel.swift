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
    var strictness = SharedState.strictness
    var pending: AccessRequest?
    /// Anything that makes the gate weaker (switching it off, taking apps out, a softer
    /// judge) waits 60 seconds first, so it's never an impulse. Making it stronger is instant.
    enum Loosening {
        case turnOff
        case apps(FamilyActivitySelection)
        case strictness(Strictness)
    }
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
        let old = selection
        let onlyAdds = new.applicationTokens.isSuperset(of: old.applicationTokens)
            && new.categoryTokens.isSuperset(of: old.categoryTokens)
            && new.webDomainTokens.isSuperset(of: old.webDomainTokens)
        if onboarded, enabled, !onlyAdds {
            // Additions take effect now; removals wait.
            var now = old
            now.applicationTokens.formUnion(new.applicationTokens)
            now.categoryTokens.formUnion(new.categoryTokens)
            now.webDomainTokens.formUnion(new.webDomainTokens)
            applySelection(now)
            loosen(.apps(new))
            return
        }
        applySelection(new)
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

    func requestTurnOff() { loosen(.turnOff) }

    func cancelTurnOff() { cancelLoosening() }

    func setStrictness(_ s: Strictness) {
        if onboarded, s.rawValue < strictness.rawValue {
            loosen(.strictness(s))
            return
        }
        if case .strictness = loosening { cancelLoosening() }
        strictness = s
        SharedState.strictness = s
    }

    private func loosen(_ change: Loosening) {
        loosening = change
        looseningAt = Date.now.addingTimeInterval(Self.looseningDelay)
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
        case .strictness(let s):
            strictness = s
            SharedState.strictness = s
            refresh()
        }
        return true
    }

    /// Re-reads shared state, prunes expired unlocks and re-applies the shield.
    func refresh() {
        if settleLoosening() { return }
        ShieldManager.apply()
        grants = SharedState.grants
        rulings = SharedState.rulings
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
        var phase: PleadView.Phase
        var id: String { app.key }
    }

    func plead(for app: GatedApp) {
        guard let token = app.token else {
            standInPlea = StandInPlea(app: app, transcript: nil, phase: .listening)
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
            }
        }
        return r
    }
}
