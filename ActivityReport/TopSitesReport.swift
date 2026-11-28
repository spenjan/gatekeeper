import DeviceActivity
import SwiftUI

extension DeviceActivityReport.Context {
    /// The sites you spent the most time on in Safari. Drawn here, shown in the site picker.
    static let topSites = Self("topSites")
}

/// Screen Time data is only readable in this extension, and nothing here leaves it:
/// the app shows this view but never sees what's in it.
@main
struct GatekeeperReport: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        TopSitesReport { TopSitesView(sites: $0) }
    }
}

struct TopSite: Identifiable {
    var domain: String
    var seconds: TimeInterval
    var id: String { domain }
}

struct TopSitesReport: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .topSites
    let content: ([TopSite]) -> TopSitesView

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> [TopSite] {
        var totals: [String: TimeInterval] = [:]
        for await device in data {
            for await segment in device.activitySegments {
                for await category in segment.categories {
                    for await site in category.webDomains {
                        guard var name = site.webDomain.domain?.lowercased() else { continue }
                        if name.hasPrefix("www.") { name.removeFirst(4) }
                        totals[name, default: 0] += site.totalActivityDuration
                    }
                }
            }
        }
        return totals
            .filter { $0.value >= 60 }
            .map { TopSite(domain: $0.key, seconds: $0.value) }
            .sorted { $0.seconds > $1.seconds }
            .prefix(5)
            .map { $0 }
    }
}

struct TopSitesView: View {
    let sites: [TopSite]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if sites.isEmpty {
                Text("No time in Safari this week.")
                    .font(TypeScale.callout)
                    .foregroundStyle(Color.gkInkSoft)
                    .padding(Space.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(Array(sites.enumerated()), id: \.element.id) { index, site in
                if index > 0 { Divider().overlay(Color.gkRule) }
                HStack(spacing: Space.m) {
                    Text(site.domain)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.gkInk)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Space.s)
                    Text(Duration.seconds(site.seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                        .font(TypeScale.wordsSmall.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.gkInkSoft)
                }
                .padding(.horizontal, Space.m)
                .frame(height: 44)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.gkSlip)
    }
}
