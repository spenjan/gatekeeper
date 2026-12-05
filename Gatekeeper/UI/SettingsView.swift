import FamilyControls
import StoreKit
import SwiftUI

/// Where Settings can go. Pages push onto Settings' own stack.
enum SettingsRoute: Hashable {
    case okieRules
    case yourRules
    case newRule
    case editRule(HouseRule)
    case removeApps
    case release(ReleaseRoute)
}

/// A case to loosen Okie, as a stack page.
struct ReleaseRoute: Hashable {
    var release: AppModel.Release
    static func == (a: Self, b: Self) -> Bool { a.release.id == b.release.id }
    func hash(into h: inout Hasher) { h.combine(release.id) }
}

/// Settings: the apps Okie holds, its rules and yours, sounds, turning it off, the small print.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var path: [SettingsRoute] = []
    @State private var sounds = SharedState.okieSounds
    @State private var choosing = false
    @State private var pickingApps = false
    @State private var pickingSites = false
    @State private var pickedApps: FamilyActivitySelection?
    @State private var pickedSites: [String]?
    @State private var reasonsFor: [GatedApp]?
    @State private var afterReasons: AppModel.Release?
    @State private var history = false
    @State private var managing = false
    /// Design check only: the "Apps Okie holds" line as the board has it.
    private var heldOverride: String?

    init() {}

    #if DEBUG
    init(scene held: String, sounds: Bool = true) {
        heldOverride = held
        _sounds = State(initialValue: sounds)
    }
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            root
                .navigationDestination(for: SettingsRoute.self) { route in
                    page(route)
                }
        }
        .sheet(isPresented: $history) { RulingsView() }
        .manageSubscriptionsSheet(isPresented: $managing)
        .confirmationDialog("What should Okie hold?", isPresented: $choosing, titleVisibility: .hidden) {
            Button("Apps") { pickingApps = true }
            Button("Websites") { pickingSites = true }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $pickingApps, onDismiss: {
            if let picked = pickedApps {
                let result = model.pickApps(picked)
                afterReasons = result.release
                if !result.needReasons.isEmpty { reasonsFor = result.needReasons } else { showAfterReasons() }
            }
            pickedApps = nil
        }) {
            AppPickerSheet(selection: model.selection) { pickedApps = $0 }
        }
        .sheet(isPresented: $pickingSites, onDismiss: {
            if let picked = pickedSites, let release = model.pickSites(picked) {
                path.append(.release(ReleaseRoute(release: release)))
            }
            pickedSites = nil
        }) {
            SitePickerSheet(sites: model.sites) { pickedSites = $0 }
        }
        .sheet(item: Binding(get: { reasonsFor.map(ReasonsBatch.init) }, set: { if $0 == nil { reasonsFor = nil } }),
               onDismiss: showAfterReasons) { batch in
            ReasonsView(apps: batch.apps) { reasonsFor = nil }
        }
    }

    private struct ReasonsBatch: Identifiable {
        var apps: [GatedApp]
        var id: String { apps.map(\.key).joined(separator: ",") }
    }

    private func showAfterReasons() {
        if let release = afterReasons { path.append(.release(ReleaseRoute(release: release))) }
        afterReasons = nil
    }

    // MARK: Root

    private var root: some View {
        OkieScrollScreen(top: 48, side: 20, bottom: 20, spacing: 12) {
            BackLink(title: "Home") { dismiss() }
                .padding(.top, topFix)
            OkieTitle(text: "Settings", size: 42, alignment: .natural)
            OkieCard {
                VStack(spacing: 0) {
                    row("Apps Okie holds", detail: heldOverride ?? held) { choosing = true }
                    row("What Okie said") { history = true }
                    row("Okie's rules") { path.append(.okieRules) }
                    row("Your rules") { path.append(.yourRules) }
                }
            }
            OkieCard {
                VStack(spacing: 0) {
                    ListRow(title: "Okie's sounds") { OkieToggle(isOn: $sounds) }
                        .onChange(of: sounds) { _, on in SharedState.okieSounds = on }
                    if model.enabled || heldOverride != nil {
                        row("Turn Okie off") { path.append(.release(ReleaseRoute(release: turnOff))) }
                    } else {
                        row("Turn Okie on") { model.setEnabled(true) }
                    }
                    row("Take apps out") { path.append(.removeApps) }
                }
            }
            OkieCard {
                VStack(spacing: 0) {
                    row("Manage subscription") { managing = true }
                    row("Terms") { open("https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") }
                    row("Privacy") { open("https://gatekeeper.spencerjanis.work/privacy") }
                    row("Help") { open("https://gatekeeper.spencerjanis.work/support") }
                }
            }
            OkieText(text: "Ask Okie \(version) \u{00B7} drawn by Haven", size: 14, lineHeight: 1.4,
                     color: Palette.inkSoft, alignment: .center)
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func page(_ route: SettingsRoute) -> some View {
        switch route {
        case .okieRules: OkieRulesView()
        case .yourRules: YourRulesView { path.append($0) }
        case .newRule: RuleEditor(target: .new) { _ in pop(to: .yourRules) }
        case .editRule(let rule):
            RuleEditor(target: .existing(rule)) { release in
                if let release {
                    path.append(.release(ReleaseRoute(release: release)))
                } else {
                    pop(to: .yourRules)
                }
            }
        case .removeApps:
            RemoveAppsView { release in
                if let release { path.append(.release(ReleaseRoute(release: release))) } else { path.removeAll() }
            }
        case .release(let r):
            ReleaseView(release: r.release) {
                if r.release.rule != nil { pop(to: .yourRules) } else { path.removeAll() }
            }
        }
    }

    /// Back to `route` if it's on the stack, else to the top of Settings.
    private func pop(to route: SettingsRoute) {
        if let i = path.lastIndex(of: route) { path.removeSubrange((i + 1)...) } else { path.removeAll() }
    }

    private func row(_ title: String, detail: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) { ListRow(title: title, detail: detail) { Chevron() } }
            .buttonStyle(.plain)
    }

    private var turnOff: AppModel.Release {
        AppModel.Release(change: .turnOff, apps: model.gatedApps)
    }

    /// "4 apps, 1 website, 1 category".
    private var held: String {
        let s = model.selection
        let apps = s.applicationTokens.count
        let sites = s.webDomainTokens.count + model.sites.count
        let groups = s.categoryTokens.count
        var parts: [String] = []
        if apps > 0 { parts.append(apps == 1 ? "1 app" : "\(apps) apps") }
        if sites > 0 { parts.append(sites == 1 ? "1 website" : "\(sites) websites") }
        if groups > 0 { parts.append(groups == 1 ? "1 category" : "\(groups) categories") }
        return parts.isEmpty ? "None yet" : parts.joined(separator: ", ")
    }

    /// The board's 48pt top is just below the status bar; the kit keeps 4pt clear of the
    /// safe area. This lines the back link up with the board where the two differ.
    private var topFix: CGFloat {
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        let inset = scene?.keyWindow?.safeAreaInsets.top ?? 0
        return min(0, 48 - (inset + 4))
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private func open(_ link: String) {
        if let url = URL(string: link) { openURL(url) }
    }
}

// MARK: - Okie's rules

/// The rules enforced in code (Rules.swift), in Okie's words. Always on.
struct OkieRulesView: View {
    @Environment(\.dismiss) private var dismiss

    static var lines: [String] {
        [
            "Okie says yes unless the reason is really bad.",
            "Real-life stuff always wins: school, work, family, getting somewhere.",
            "Okie needs at least \(Rules.minimumWords) words to go on.",
            "Same excuse over and over? Okie notices.",
            "Okie picks how long you get: \(minutes). Need longer? Ask, and say why.",
            "Okie taps you \(Rules.warningMinutes) minutes before time's up.",
            "After a no, you can ask once more. After two, Okie naps for \(Int(Rules.cooldownLength / 60)) minutes.",
            "Free passes skip the chat: \(Rules.passesPerWindow) a week, \(Rules.passMinutes) minutes each.",
        ]
    }

    /// "15, 30, 45 or 60 minutes".
    private static var minutes: String {
        let d = Rules.durations.map(String.init)
        return d.dropLast().joined(separator: ", ") + " or " + (d.last ?? "") + " minutes"
    }

    var body: some View {
        OkieScreen {
            BackLink(title: "Settings") { dismiss() }
            OkieSays(mood: .listening, text: "These are mine. They're always on.", okieWidth: 84)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Self.lines, id: \.self) { line in
                        HStack(alignment: .top, spacing: 12) {
                            Circle().fill(Color.okSunny)
                                .frame(width: 10, height: 10)
                                .background(Circle().fill(Color.okBlue).padding(-2))
                                .padding(.top, 8)
                            OkieText(text: line, size: 17, lineHeight: 1.4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.okCard, in: CrayonShape())
                .overlay(CrayonShape().strokeBorder(Color.okLine, lineWidth: 2))
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

// MARK: - Your rules

struct YourRulesView: View {
    var go: (SettingsRoute) -> Void = { _ in }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private var rulesOverride: [HouseRule]?

    init(go: @escaping (SettingsRoute) -> Void = { _ in }) { self.go = go }

    #if DEBUG
    init(scene rules: [String]) { rulesOverride = rules.map { HouseRule(text: $0) } }
    #endif

    private var rules: [HouseRule] { rulesOverride ?? model.customRules }

    var body: some View {
        OkieScreen(spacing: 10) {
            BackLink(title: "Settings") { dismiss() }
            OkieTitle(text: "Your rules", size: 42, alignment: .natural)
            OkieText(text: "Okie follows these on top of its own. They can only make Okie stricter.",
                     size: 17, lineHeight: 1.4, color: Palette.inkSoft)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(rules) { rule in
                        Button { go(.editRule(rule)) } label: {
                            ListRow(title: rule.text, long: true) { EmptyView() }
                        }
                        .buttonStyle(.plain)
                    }
                    Text("\(rules.count) of \(Rules.customRuleLimit)")
                        .sans(15, .regular, 1.4).foregroundStyle(Color.okInkSoft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            OkieButton("Add a rule", kind: .secondary) { go(.newRule) }
                .disabled(rules.count >= Rules.customRuleLimit)
        }
    }
}

// MARK: - Take apps out

/// Pick apps to take off Okie's list. Taking them out is a case for Okie, then 60 seconds.
struct RemoveAppsView: View {
    /// With the case to hear, or nil when the apps came out right away (Okie off).
    var done: (AppModel.Release?) -> Void = { _ in }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    private var appsOverride: [GatedApp]?

    init(done: @escaping (AppModel.Release?) -> Void = { _ in }) { self.done = done }

    #if DEBUG
    init(scene apps: [GatedApp], picked: Set<String>) {
        appsOverride = apps
        _picked = State(initialValue: picked)
    }
    #endif

    private var apps: [GatedApp] { appsOverride ?? model.gatedApps }

    var body: some View {
        OkieScreen(spacing: 14) {
            BackLink(title: "Back") { dismiss() }
            OkieTitle(text: "Take apps off Okie's list", size: 38, alignment: .natural)
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(apps) { app in
                        Button { toggle(app) } label: { appRow(app) }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(picked.contains(app.key) ? .isSelected : [])
                    }
                    OkieText(text: "Taking an app out is a quick chat with Okie, then 60 seconds.",
                             size: 16, lineHeight: 1.4, color: Palette.inkSoft)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            OkieButton("Ask Okie") { ask() }.disabled(picked.isEmpty)
        }
    }

    private func appRow(_ app: GatedApp) -> some View {
        HStack(spacing: 14) {
            CheckCircle(on: picked.contains(app.key))
            AppIcon(app: app, side: 44)
            AppName(app: app).sans(18, .heavy)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(Color.okCard, in: CrayonShape())
        .overlay(CrayonShape().strokeBorder(Color.okLine, lineWidth: 2))
        .contentShape(CrayonShape())
    }

    private func toggle(_ app: GatedApp) {
        if picked.contains(app.key) { picked.remove(app.key) } else { picked.insert(app.key) }
    }

    private func ask() {
        let leaving = apps.filter { picked.contains($0.key) }
        var new = model.selection
        for app in leaving { if let token = app.token { new.applicationTokens.remove(token) } }
        if model.onboarded, model.enabled {
            done(AppModel.Release(change: .apps(new), apps: leaving))
        } else {
            model.saveSelection(new)
            done(nil)
        }
    }
}

/// A list row as the boards draw it: at least 44pt of content, 3pt above and below, then a
/// 2pt warm line under it (52pt in all). The kit's `SettingsRow` is 44pt with the line inside.
struct ListRow<Trailing: View>: View {
    var title: String
    var detail: String? = nil
    /// Long titles (your own rules) break lines like the browser; short labels use Text,
    /// whose height isn't rounded up.
    var long = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    if long {
                        OkieText(text: title, size: 18, weight: .bold)
                    } else {
                        Text(title).sans(18, .bold).fixedSize(horizontal: false, vertical: true)
                    }
                    if let detail {
                        Text(detail).sans(15, .regular, 1.35).foregroundStyle(Color.okInkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
            .frame(minHeight: 44)
            .padding(.vertical, 3)
            .padding(.horizontal, 16)
            Rectangle().fill(Color.okLine).frame(height: 2)
        }
        .contentShape(Rectangle())
    }
}
