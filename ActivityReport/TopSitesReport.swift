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
        VStack(alignment: .leading, spacing: 12) {
            if sites.isEmpty {
                Text("No time in Safari this week.")
                    .sans(15, .semibold)
                    .foregroundStyle(Color.okInkSoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Drawn as the Sites board's rows. This report can't be tapped through to the
            // picker, so the circle only marks the row.
            ForEach(sites) { site in
                HStack(spacing: 12) {
                    Circle().strokeBorder(Color.okInkSoft, lineWidth: 2.5).frame(width: 30, height: 30)
                    Text(site.domain)
                        .sans(18, .heavy)
                        .foregroundStyle(Color.okInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Duration.seconds(site.seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow)))
                        .sans(15, .semibold)
                        .monospacedDigit()
                        .foregroundStyle(Color.okInkSoft)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.okPaper)
    }
}
