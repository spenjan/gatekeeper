import DeviceActivity
import Foundation

/// Each grant schedules a one-off DeviceActivity interval named "unlock.<grant id>".
/// iOS wakes this extension 2 minutes before it ends (the warning) and when it ends
/// (put the shield back), even if Gatekeeper isn't running.
final class ActivityMonitorExtension: DeviceActivityMonitor {
    override func intervalWillEndWarning(for activity: DeviceActivityName) {
        super.intervalWillEndWarning(for: activity)
        guard let grant = grant(for: activity), let key = SharedState.key(for: grant.token) else { return }
        PleadNotifications.postWarning(key: key, appName: grant.appName ?? SharedState.appName(for: grant.token))
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        let grant = grant(for: activity)
        ShieldManager.apply(ending: grantID(activity))
        DeviceActivityCenter().stopMonitoring([activity])
        if let grant, let key = SharedState.key(for: grant.token) {
            SharedState.markExpired(key)
            PleadNotifications.postTimesUp(key: key, appName: grant.appName ?? SharedState.appName(for: grant.token))
        }
    }

    private func grantID(_ activity: DeviceActivityName) -> UUID? {
        let raw = activity.rawValue
        guard raw.hasPrefix("unlock.") else { return nil }
        return UUID(uuidString: String(raw.dropFirst("unlock.".count)))
    }

    private func grant(for activity: DeviceActivityName) -> UnlockGrant? {
        guard let id = grantID(activity) else { return nil }
        return SharedState.grants.first { $0.id == id }
    }
}
