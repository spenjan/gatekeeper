import DeviceActivity
import Foundation

/// Each grant schedules a one-off DeviceActivity interval named "unlock.<grant id>".
/// iOS wakes this extension 2 minutes before it ends (the warning) and when it ends
/// (put the shield back), even if Gatekeeper isn't running. A usage cap on the same
/// interval is a backstop for when the date or time has been changed.
final class ActivityMonitorExtension: DeviceActivityMonitor {
    override func intervalWillEndWarning(for activity: DeviceActivityName) {
        super.intervalWillEndWarning(for: activity)
        if pass(for: activity) != nil {
            PleadNotifications.postPassWarning()
            return
        }
        guard let grant = grant(for: activity), let key = SharedState.key(for: grant.token) else { return }
        PleadNotifications.postWarning(key: key, appName: grant.appName ?? SharedState.appName(for: grant.token),
                                       closes: grant.expires)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        if let id = passID(activity) {
            let wasLive = SharedState.everythingPass?.id == id
            ShieldManager.apply(ending: id)
            DeviceActivityCenter().stopMonitoring([activity])
            if wasLive { PleadNotifications.postPassOver() }
            return
        }
        let grant = grant(for: activity)
        ShieldManager.apply(ending: grantID(activity))
        DeviceActivityCenter().stopMonitoring([activity])
        if let grant, let key = SharedState.key(for: grant.token) {
            SharedState.markExpired(key)
            PleadNotifications.postTimesUp(token: grant.token, key: key,
                                           appName: grant.appName ?? SharedState.appName(for: grant.token))
        }
    }

    /// The grant's app has been used for as long as it was granted. If the date or time
    /// was changed to stretch the unlock, the boot clock catches it and the shield returns.
    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)
        if let pass = pass(for: activity) {
            guard !pass.isLive(bootClock: BootClock.now + 60) else { return }
            ShieldManager.apply(ending: pass.id)
            DeviceActivityCenter().stopMonitoring([activity])
            PleadNotifications.postPassOver()
            return
        }
        // A minute of slack, since usage is counted in whole minutes.
        guard let grant = grant(for: activity), !grant.isLive(bootClock: BootClock.now + 60) else { return }
        ShieldManager.apply(ending: grant.id)
        DeviceActivityCenter().stopMonitoring([activity])
        if let key = SharedState.key(for: grant.token) {
            SharedState.markExpired(key)
            PleadNotifications.postTimesUp(token: grant.token, key: key,
                                           appName: grant.appName ?? SharedState.appName(for: grant.token))
        }
    }

    private func passID(_ activity: DeviceActivityName) -> UUID? {
        let raw = activity.rawValue
        guard raw.hasPrefix("pass.") else { return nil }
        return UUID(uuidString: String(raw.dropFirst("pass.".count)))
    }

    private func pass(for activity: DeviceActivityName) -> EverythingPass? {
        guard let id = passID(activity), let pass = SharedState.everythingPass, pass.id == id else { return nil }
        return pass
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
