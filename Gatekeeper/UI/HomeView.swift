import FamilyControls
import ManagedSettings
import SwiftUI

/// Home: where the gate stands, today in three numbers, and the apps behind it.
/// Each app is one line; everything else about it is a tap away.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var pickingApps = false
    @State private var pickingSites = false
    /// Saved once the picker is gone, so a sheet that follows (reasons, a case) can show.
    @State private var pickedApps: FamilyActivitySelection?
    @State private var pickedSites: [String]?
    @State private var showSettings = false
    @State private var showRulings = Screenshots.scene == "rulings"
    @AppStorage("homePeriod") private var period: AppModel.Period = .today

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xxl) {
                    GateHero()
                    if !Screenshots.active, let problem = Judge.availabilityProblem {
                        Text(problem)
                            .font(TypeScale.callout)
                            .foregroundStyle(Color.gkDenied)
                            .wraps()
                            .slip(padding: Space.m)
                    }
                    record
                    apps
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.l)
            }
            .paperBackground()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showRulings = true } label: { Image(systemName: "list.bullet.rectangle.portrait") }
                        .accessibilityLabel("Rulings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showRulings) { RulingsView() }
            .sheet(item: Binding(get: { model.sheet }, set: { if $0 == nil { model.closeSheet() } })) { sheet in
                switch sheet {
                case .reasons(let apps): ReasonsView(apps: apps)
                case .release(let release): ReleaseView(release: release)
                case .app(let app): AppDetailView(app: app)
                }
            }
            .sheet(isPresented: $pickingApps, onDismiss: {
                if let picked = pickedApps { model.saveSelection(picked) }
                pickedApps = nil
            }) {
                AppPickerSheet(selection: model.selection) { pickedApps = $0 }
            }
            .sheet(isPresented: $pickingSites, onDismiss: {
                if let picked = pickedSites { model.saveSites(picked) }
                pickedSites = nil
            }) {
                SitePickerSheet(sites: model.sites) { pickedSites = $0 }
            }
        }
    }

    // MARK: Record

    private var record: some View {
        let r = model.record(for: period)
        return VStack(alignment: .leading, spacing: Space.s) {
            Menu {
                Picker("Period", selection: $period) {
                    ForEach(AppModel.Period.allCases) { Text($0.rawValue).tag($0) }
                }
            } label: {
                HStack(spacing: Space.xs) {
                    GroupLabel(period.rawValue)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(Color.gkInkSoft)
                }
                .contentShape(.rect)
            }
            .accessibilityLabel("Showing \(period.rawValue)")
            HStack(alignment: .top, spacing: Space.m) {
                tally(r.walkedAway, "Walked away", .gkInk)
                tally(r.granted, "Granted", .gkGranted)
                tally(r.denied, "Denied", .gkDenied)
            }
        }
    }

    private func tally(_ n: Int, _ word: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(n)")
                .font(TypeScale.display(40))
                .monospacedDigit()
                .foregroundStyle(n > 0 ? color : Color.gkInkSoft)
            Text(word)
                .font(TypeScale.label)
                .textCase(.uppercase)
                .tracking(1)
                .foregroundStyle(Color.gkInkSoft)
                .wraps()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Apps

    private var apps: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.l) {
                GroupLabel("Behind the gate")
                Spacer()
                Button { pickingApps = true } label: { Label("Add app", systemImage: "plus") }
                Button { pickingSites = true } label: { Label("Add site", systemImage: "plus") }
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color.gkInk)
            VStack(spacing: 0) {
                let apps = model.gatedApps
                let sites = model.selection.webDomainTokens
                let named = model.sites
                let siteCount = sites.count + named.count
                let categories = model.selection.categoryTokens
                if apps.isEmpty, siteCount == 0, categories.isEmpty {
                    Text("Nothing yet. Add an app or a site.")
                        .font(TypeScale.callout)
                        .foregroundStyle(Color.gkInkSoft)
                        .padding(.vertical, Space.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(Array(apps.enumerated()), id: \.element) { index, app in
                    if index > 0 { Divider().overlay(Color.gkRule) }
                    AppRow(app: app)
                }
                if siteCount > 0 {
                    if !apps.isEmpty { Divider().overlay(Color.gkRule) }
                    BlockedGroup(title: "Safari", symbol: "safari.fill", color: 0x1E88E5,
                                 count: siteCount == 1 ? "1 website" : "\(siteCount) websites") {
                        ForEach(named, id: \.self) { Text($0).wraps() }
                        ForEach(Array(sites), id: \.self) { SwiftUI.Label($0) }
                        if !named.isEmpty {
                            EditLink("Change websites") { pickingSites = true }
                        }
                        if !sites.isEmpty {
                            EditLink(named.isEmpty ? "Change websites" : "Change the ones picked from Screen Time") {
                                pickingApps = true
                            }
                        }
                    }
                }
                if !categories.isEmpty {
                    if !apps.isEmpty || siteCount > 0 { Divider().overlay(Color.gkRule) }
                    BlockedGroup(title: "Categories", symbol: "square.grid.2x2.fill", color: 0x4B5A72,
                                 count: categories.count == 1 ? "1 category" : "\(categories.count) categories") {
                        ForEach(Array(categories), id: \.self) { SwiftUI.Label($0) }
                        EditLink("Change categories") { pickingApps = true }
                    }
                }
            }
            .slip(padding: Space.m)
            if !model.selection.categoryTokens.isEmpty || !model.selection.webDomainTokens.isEmpty || !model.sites.isEmpty {
                Text("Websites and whole categories stay blocked. Pick apps one by one to make a case for them.")
                    .font(TypeScale.footnote)
                    .foregroundStyle(Color.gkInkSoft)
                    .wraps()
            }
            Text("Your words and every ruling stay on this iPhone.")
                .font(TypeScale.footnote)
                .foregroundStyle(Color.gkInkSoft)
                .wraps()
                .padding(.top, Space.s)
        }
    }
}

/// What one app is doing right now, in a word or two.
enum AppStatus: Equatable {
    case open(until: Date, pass: Bool)
    case waiting(until: Date)
    case gated
    case gateOff

    @MainActor static func of(_ app: GatedApp, model: AppModel) -> AppStatus {
        guard model.enabled else { return .gateOff }
        if let pass = model.livePass { return .open(until: pass.expires, pass: true) }
        if let grant = app.token.flatMap({ model.grant(for: $0) }) {
            return .open(until: grant.expires, pass: grant.reason == Court.passReason)
        }
        if let until = Rules.cooldownEnds(for: app.key, rulings: model.rulings) { return .waiting(until: until) }
        return .gated
    }
}

/// One gated app: icon, name, and one line of status. Tap for everything else.
struct AppRow: View {
    let app: GatedApp
    @Environment(AppModel.self) private var model

    var body: some View {
        let status = AppStatus.of(app, model: model)
        Button { model.showApp(app) } label: {
            HStack(spacing: Space.m) {
                AppIcon(app: app, side: 36)
                VStack(alignment: .leading, spacing: 2) {
                    AppName(app: app)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.gkInk)
                        .multilineTextAlignment(.leading)
                        .wraps()
                    line(status)
                        .font(TypeScale.wordsSmall)
                        .monospacedDigit()
                        .multilineTextAlignment(.leading)
                        .wraps()
                }
                Spacer(minLength: Space.s)
                switch status {
                case .open: StatusTag(text: "OPEN", color: .gkGranted)
                case .waiting: StatusTag(text: "WAIT", color: .gkWaiting)
                default: EmptyView()
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.gkInkSoft)
            }
            .padding(.vertical, Space.s)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func line(_ status: AppStatus) -> some View {
        switch status {
        case .open(let until, let pass):
            Text("\(pass ? "Free pass" : "Open") \u{00B7} \(Text(until, style: .timer)) left")
                .foregroundStyle(Color.gkGranted)
        case .waiting(let until):
            Text("Ask again at \(until.clockTime)").foregroundStyle(Color.gkWaiting)
        case .gated, .gateOff:
            TimelineView(.periodic(from: .now, by: 15)) { context in
                Text("\(BlockedTime.seconds(for: app.key, at: context.date).tally) kept off")
                    .foregroundStyle(Color.gkInkSoft)
                    .contentTransition(.numericText())
            }
        }
    }
}

/// Opens the picker for what's in a group. Taking something out still takes a case.
struct EditLink: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "pencil")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.gkInk)
                .multilineTextAlignment(.leading)
                .wraps()
        }
        .buttonStyle(.plain)
        .padding(.top, Space.xs)
    }
}

/// Websites or categories behind the gate, as one row that opens to show each one.
struct BlockedGroup<Content: View>: View {
    let title: String
    let symbol: String
    let color: UInt32
    let count: String
    @ViewBuilder var content: Content
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { open.toggle() } } label: {
                HStack(spacing: Space.m) {
                    RoundedRectangle(cornerRadius: 36 * 0.23, style: .continuous)
                        .fill(Color(uiColor: UIColor(hex: color)))
                        .overlay {
                            Image(systemName: symbol)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.gkInk)
                            .wraps()
                        Text(count)
                            .font(TypeScale.wordsSmall)
                            .foregroundStyle(Color.gkInkSoft)
                            .wraps()
                    }
                    Spacer(minLength: Space.s)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.gkInkSoft)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .padding(.vertical, Space.s)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? "Hides the list" : "Shows the list")
            if open {
                VStack(alignment: .leading, spacing: Space.s) {
                    content
                }
                .font(TypeScale.callout)
                .foregroundStyle(Color.gkInk)
                .padding(.leading, 36 + Space.m)
                .padding(.bottom, Space.s)
            }
        }
    }
}

/// Total time this app has spent behind the gate, ticking while it's shut.
struct KeptOff: View {
    let appKey: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let seconds = BlockedTime.seconds(for: appKey, at: context.date)
            Text("\(seconds.tally) kept off")
                .font(TypeScale.wordsSmall.weight(.bold))
                .foregroundStyle(Color.gkInk)
                .monospacedDigit()
                .contentTransition(.numericText())
                .wraps()
        }
        .accessibilityLabel("Kept off for \(Duration.seconds(BlockedTime.seconds(for: appKey)).formatted(.units(allowed: [.days, .hours, .minutes], width: .wide)))")
    }
}

/// The gate, front and centre: a stamp that says where it stands, then one thing to do.
/// Turning it off is instant to start but takes a case; free passes live in that case.
struct GateHero: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.loosening != nil {
                LooseningCountdown()
            } else if !model.enabled {
                off
            } else if let pass = model.livePass {
                open(pass)
            } else {
                on
            }
        }
        .slip(padding: Space.l)
    }

    private var on: some View {
        let count = model.gatedApps.count
        return VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .center) {
                StampView(stamp: .gated, width: 150)
                    .padding(.leading, -Space.s)
                Spacer(minLength: Space.s)
                Button("Turn off") { model.requestTurnOff() }
                    .font(.system(size: 13, weight: .heavy).width(.condensed))
                    .textCase(.uppercase)
                    .tracking(1)
                    .foregroundStyle(Color.gkInk)
                    .padding(.horizontal, Space.m)
                    .padding(.vertical, Space.s)
                    .overlay(RoundedRectangle(cornerRadius: Space.buttonRadius).strokeBorder(Color.gkRule, lineWidth: 1))
            }
            Text(count == 1 ? "1 app is behind the gate." : "\(count) apps are behind the gate.")
                .font(TypeScale.body)
                .foregroundStyle(Color.gkInk)
                .wraps()
            PassPips()
        }
    }

    private var off: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Headline("The gate is off", size: 30)
            Text("Your apps open freely.")
                .font(TypeScale.callout)
                .foregroundStyle(Color.gkInkSoft)
                .wraps()
            Button("Turn it on") { model.setEnabled(true) }
                .buttonStyle(InkButtonStyle(color: .gkGranted))
        }
    }

    private func open(_ pass: EverythingPass) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .center) {
                StampView(stamp: .granted, width: 150)
                    .padding(.leading, -Space.s)
                Spacer(minLength: Space.s)
                Button("Lock now") { model.endEverythingPass() }
                    .font(.system(size: 13, weight: .heavy).width(.condensed))
                    .textCase(.uppercase)
                    .tracking(1)
                    .foregroundStyle(Color.gkInk)
                    .padding(.horizontal, Space.m)
                    .padding(.vertical, Space.s)
                    .overlay(RoundedRectangle(cornerRadius: Space.buttonRadius).strokeBorder(Color.gkRule, lineWidth: 1))
            }
            Text("Everything is open on a free pass \u{00B7} \(Text(pass.expires, style: .timer)) left")
                .font(TypeScale.body)
                .monospacedDigit()
                .foregroundStyle(Color.gkInk)
                .wraps()
            PassPips()
        }
    }
}

/// Free passes as three small marks: filled ones are left, hollow ones are used.
struct PassPips: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let left = model.passesLeft
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            HStack(spacing: 5) {
                ForEach(0..<Rules.passesPerWindow, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(i < left ? Color.gkInk : Color.clear)
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Color.gkInk, lineWidth: 1.5))
                        .frame(width: 12, height: 12)
                }
            }
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            Text(model.passSummary)
                .font(TypeScale.footnote)
                .foregroundStyle(Color.gkInkSoft)
                .wraps()
        }
        .accessibilityElement(children: .combine)
    }
}

/// The 60 seconds before anything that weakens the gate takes effect, with a way out.
struct LooseningCountdown: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let change = model.loosening, let at = model.looseningAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, Int(at.timeIntervalSince(context.date).rounded()))
                    .countdown
                HStack(spacing: Space.m) {
                    Text(title(change, left))
                        .font(.system(size: 16, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.gkInk)
                        .wraps()
                    Spacer()
                    Button(keep(change)) { model.cancelLoosening() }
                        .font(.system(size: 13, weight: .heavy).width(.condensed))
                        .textCase(.uppercase)
                        .foregroundStyle(Color.gkInk)
                }
                .onChange(of: context.date) { _, now in model.settleLoosening(now: now) }
            }
        }
    }

    private func title(_ change: AppModel.Loosening, _ left: String) -> String {
        switch change {
        case .turnOff: return "Gate off in \(left)"
        case .apps: return "Apps leave the gate in \(left)"
        case .sites: return "Sites leave the gate in \(left)"
        case .strictness(let s): return "\(s.title) in \(left)"
        case .reason: return "New reason in \(left)"
        case .rules: return "Rule change in \(left)"
        }
    }

    private func keep(_ change: AppModel.Loosening) -> String {
        switch change {
        case .turnOff: return "Keep it on"
        case .apps, .sites: return "Keep them"
        case .strictness: return "Keep \(model.strictness.title)"
        case .reason: return "Keep the old one"
        case .rules: return "Keep my rules"
        }
    }
}

private extension Int {
    /// "42s" under a minute, "9:05" above.
    var countdown: String {
        self < 60 ? "\(self)s" : "\(self / 60):\(String(format: "%02d", self % 60))"
    }
}

extension Ruling.Outcome {
    var label: String {
        switch self {
        case .granted: return "Granted"
        case .denied: return "Denied"
        case .walkedAway: return "Walked away"
        case .freePass: return "Free pass"
        }
    }
}
