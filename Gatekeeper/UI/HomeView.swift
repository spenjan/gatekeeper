import FamilyControls
import ManagedSettings
import SwiftUI

/// Where you go from Home: an app's own board, or what Okie said.
enum HomeRoute: Hashable {
    case app(GatedApp)
    case history
}

/// Everything Home shows, worked out once from the model (or handed in by a design scene).
struct HomeState {
    enum Mode {
        /// Okie's on duty: the sunny card counts today's walk-aways.
        case on(walkedAway: Int)
        /// A free pass has everything open.
        case pass(minutesLeft: Int)
        /// Okie said okay to turning off; it happens when the countdown ends.
        case goingOff(secondsLeft: Int)
        /// The gate is off.
        case off
        /// Nothing behind the gate yet.
        case empty
    }

    enum Tone { case soft, grass, brick }

    struct Row: Identifiable {
        enum Kind {
            case app(GatedApp)
            case categories(Set<ActivityCategoryToken>)
            /// Design scenes: a stand-in category with a letter tile.
            case standIn(name: String, color: UInt32)
            case sites(count: Int)
        }
        var id: String
        var kind: Kind
        var detail: String
        var tone: Tone = .soft
    }

    var mode: Mode
    var rows: [Row] = []
    var passesLeft = Rules.passesPerWindow
    /// "2 free passes left this week".
    var passLine = ""
    /// Okie can't run on this iPhone (Apple Intelligence missing or off).
    var problem: String?

    static func passLine(_ left: Int) -> String {
        left == 1 ? "1 free pass left this week" : "\(left) free passes left this week"
    }
}

extension HomeState.Tone {
    var color: Color {
        switch self {
        case .soft: .okInkSoft
        case .grass: .okGrass
        case .brick: .okBrick
        }
    }
}

extension HomeState {
    /// Home as it stands at `now`.
    @MainActor static func live(_ model: AppModel, now: Date) -> HomeState {
        let apps = model.gatedApps
        let categories = model.selection.categoryTokens
        let siteCount = model.selection.webDomainTokens.count + model.sites.count
        let left = model.passesLeft
        var state = HomeState(mode: .off, passesLeft: left, passLine: passLine(left),
                              problem: Screenshots.active ? nil : Judge.availabilityProblem)

        let pass = model.livePass
        if apps.isEmpty, categories.isEmpty, siteCount == 0 {
            state.mode = .empty
            return state
        } else if let at = model.turningOffAt, model.enabled {
            state.mode = .goingOff(secondsLeft: max(0, Int(at.timeIntervalSince(now).rounded(.up))))
        } else if !model.enabled {
            state.mode = .off
        } else if let pass {
            state.mode = .pass(minutesLeft: minutesLeft(until: pass.expires, now: now))
        } else {
            state.mode = .on(walkedAway: model.record(for: .today).walkedAway)
        }

        /// What Okie's doing with everything that isn't one app: held, open on a pass, or open.
        func groupLine() -> (String, Tone) {
            if !model.enabled { return ("Open", .soft) }
            if pass != nil { return ("Open on your free pass", .grass) }
            return ("Okie's holding it", .soft)
        }

        for app in apps {
            let (line, tone) = appLine(app, model: model, now: now)
            state.rows.append(Row(id: app.key, kind: .app(app), detail: line, tone: tone))
        }
        if !categories.isEmpty {
            let (line, tone) = groupLine()
            let count = categories.count == 1 ? "1 category" : "\(categories.count) categories"
            state.rows.append(Row(id: "categories", kind: .categories(categories), detail: "\(count) \u{00B7} \(line)",
                                  tone: tone))
        }
        if siteCount > 0 {
            let (line, tone) = groupLine()
            let count = siteCount == 1 ? "1 website" : "\(siteCount) websites"
            state.rows.append(Row(id: "sites", kind: .sites(count: siteCount), detail: "\(count) \u{00B7} \(line)",
                                  tone: tone))
        }
        return state
    }

    /// One app's line: open with time left (grass), Okie said no (brick), or held (soft).
    @MainActor static func appLine(_ app: GatedApp, model: AppModel, now: Date) -> (String, Tone) {
        switch AppStatus.of(app, model: model, now: now) {
        case .gateOff: return ("Open", .soft)
        case .open(let until, true): return model.livePass != nil
            ? ("Open on your free pass", .grass)
            : ("Open \u{00B7} \(minutesLeft(until: until, now: now)) min left", .grass)
        case .open(let until, false): return ("Open \u{00B7} \(minutesLeft(until: until, now: now)) min left", .grass)
        case .waiting(let until): return ("Okie said not now \u{00B7} back at \(until.shortClock)", .brick)
        case .gated: return ("Okie's holding it", .soft)
        }
    }

    static func minutesLeft(until: Date, now: Date) -> Int {
        max(1, Int((until.timeIntervalSince(now) / 60).rounded(.up)))
    }
}

/// What one app is doing right now.
enum AppStatus: Equatable {
    case open(until: Date, pass: Bool)
    case waiting(until: Date)
    case gated
    case gateOff

    @MainActor static func of(_ app: GatedApp, model: AppModel, now: Date = .now) -> AppStatus {
        guard model.enabled else { return .gateOff }
        if let pass = model.livePass { return .open(until: pass.expires, pass: true) }
        if let grant = app.token.flatMap({ model.grant(for: $0) }) {
            return .open(until: grant.expires, pass: grant.reason == Court.passReason)
        }
        if let until = Rules.cooldownEnds(for: app.key, rulings: model.rulings, now: now) { return .waiting(until: until) }
        return .gated
    }
}

/// Home: Okie's sunny card, the apps it holds, and the free passes left.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [HomeRoute] = []
    @State private var pickingApps = false
    @State private var pickingSites = false
    /// Saved once the picker is gone, so a sheet that follows (reasons, a case) can show.
    @State private var pickedApps: FamilyActivitySelection?
    @State private var pickedSites: [String]?
    @State private var showSettings = false
    private var fixture: HomeState?

    init() {
        if Screenshots.scene == "rulings" { _path = State(initialValue: [.history]) }
    }

    #if DEBUG
    /// Board fixtures: Home exactly as given.
    init(scene: HomeState) {
        fixture = scene
    }
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let fixture {
                    board(fixture)
                } else {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        board(.live(model, now: context.date))
                            .onChange(of: context.date) { _, now in model.settleLoosening(now: now) }
                    }
                }
            }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .app(let app): AppDetailView(app: app)
                case .history: RulingsView()
                }
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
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

    private func board(_ state: HomeState) -> some View {
        HomeBoard(state: state, actions: HomeBoard.Actions(
            settings: { showSettings = true },
            history: { path.append(.history) },
            row: { kind in
                switch kind {
                case .app(let app): path.append(.app(app))
                case .categories: pickingApps = true
                case .sites: if model.sites.isEmpty { pickingApps = true } else { pickingSites = true }
                case .standIn: break
                }
            },
            endPass: { model.endEverythingPass() },
            keepOn: { model.cancelTurnOff() },
            turnOn: { model.setEnabled(true) },
            pickApps: { pickingApps = true }
        ))
    }
}

/// Home drawn from a `HomeState`. Every board on the design's "Home" page.
struct HomeBoard: View {
    struct Actions {
        var settings: () -> Void = {}
        var history: () -> Void = {}
        var row: (HomeState.Row.Kind) -> Void = { _ in }
        var endPass: () -> Void = {}
        var keepOn: () -> Void = {}
        var turnOn: () -> Void = {}
        var pickApps: () -> Void = {}
    }

    var state: HomeState
    var actions = Actions()

    var body: some View {
        HomeScreen(spacing: { if case .empty = state.mode { 18 } else { 12 } }()) {
            header
            if let problem = state.problem {
                OkieText(text: problem, size: 16, weight: .bold, lineHeight: 1.4, color: Palette.brick)
            }
            switch state.mode {
            case .on(let walkedAway):
                Button(action: actions.history) {
                    SunnyCard(mood: .hello, title: walkedAway == 1 ? "1 time" : "\(walkedAway) times",
                              line: "you walked away today", chevron: true)
                }
                .buttonStyle(.plain)
                rows(tappable: true)
                passes
            case .pass(let minutes):
                SunnyCard(mood: .okay, title: "Free pass", line: "Everything's open. \(minutes) min left.")
                OkieButton("End it now", kind: .secondary, action: actions.endPass)
                rows(tappable: true)
                passes
            case .goingOff(let seconds):
                SunnyCard(mood: .listening, title: "Off duty in \(seconds / 60):\(String(format: "%02d", seconds % 60))",
                          line: "Okie said okay to turning off. You can still change your mind.")
                OkieButton("Keep Okie on", kind: .secondary, action: actions.keepOn)
                rows(tappable: false)
            case .off:
                SunnyCard(mood: .napping, title: "Okie's off duty",
                          line: "Your apps are open until you turn it back on.")
                rows(tappable: false)
                Spacer(minLength: 0)
                OkieButton("Turn Okie back on", action: actions.turnOn)
            case .empty:
                VStack(spacing: 16) {
                    OkieView(mood: .hello, width: 220)
                    OkieTitle(text: "Okie's not holding anything", size: 38)
                    OkieLede(text: "Pick the apps that eat your day and Okie will hold them for you.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                OkieButton("Pick apps", action: actions.pickApps)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            OkieTitle(text: "Okie", size: 46, alignment: .natural)
            Spacer(minLength: 0)
            Button(action: actions.settings) {
                SlidersGlyph().frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .frame(height: 46 * 1.05)
    }

    @ViewBuilder private func rows(tappable: Bool) -> some View {
        ForEach(state.rows) { row in
            if tappable {
                Button { actions.row(row.kind) } label: { HomeRow(row: row, chevron: true) }
                    .buttonStyle(.plain)
            } else {
                HomeRow(row: row, chevron: false)
            }
        }
    }

    private var passes: some View {
        HStack(spacing: 10) {
            OkieText(text: state.passLine, size: 16, weight: .heavy, color: Palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            PassDots(left: state.passesLeft, total: Rules.passesPerWindow)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The sunny card at the top of Home: Okie, a big line, a small line.
struct SunnyCard: View {
    var mood: OkieMood
    var title: String
    var line: String
    var chevron = false

    var body: some View {
        HStack(spacing: 14) {
            OkieView(mood: mood, width: 96, ink: .white)
            VStack(alignment: .leading, spacing: 2) {
                OkieText(text: title, size: 28, weight: .heavy, lineHeight: 1.05, color: Palette.onSunny)
                OkieText(text: line, size: 16, weight: .semibold, lineHeight: 1.3, color: Palette.onSunny)
            }
            // Chrome wraps a hair sooner than UIKit here ("Off duty in 0:42" just doesn't fit).
            .padding(.trailing, 0.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            if chevron { Chevron(color: .okOnSunny) }
        }
        .padding(16)
        .background(Color.okSunny, in: CrayonShape())
        .contentShape(CrayonShape())
        .accessibilityElement(children: .combine)
    }
}

/// One line on Home: an app (or the categories, or the websites) and what Okie's doing with it.
struct HomeRow: View {
    var row: HomeState.Row
    var chevron: Bool

    var body: some View {
        switch row.kind {
        case .app(let app):
            ListRow(detail: row.detail, tone: row.tone, chevron: chevron) {
                AppIcon(app: app, side: 44)
            } name: {
                // Before Okie has seen its name, only Screen Time can draw it.
                if let name = app.knownName { Text(name) } else { AppName(app: app) }
            }
        case .categories(let tokens):
            if tokens.count == 1, let token = tokens.first {
                ListRow(detail: row.detail, tone: row.tone, chevron: chevron) {
                    Label(token).labelStyle(.iconOnly).scaleEffect(44 / 28)
                } name: {
                    Label(token).labelStyle(.titleOnly)
                }
            } else {
                ListRow(detail: row.detail, tone: row.tone, chevron: chevron) {
                    if let token = tokens.first {
                        Label(token).labelStyle(.iconOnly).scaleEffect(44 / 28)
                    }
                } name: { Text("Categories") }
            }
        case .standIn(let name, let color):
            ListRow(detail: row.detail, tone: row.tone, chevron: chevron) {
                AppTile(letter: String(name.prefix(1)), color: Color(hex: color))
            } name: { Text(name) }
        case .sites:
            ListRow(detail: row.detail, tone: row.tone, chevron: chevron) {
                AppTile(letter: "W", color: .okBlue)
            } name: { Text("Websites") }
        }
    }
}

/// The kit's `AppRow`, with two differences: the name can be a view (a `Label(token)` only
/// Screen Time can draw), and its line is 24pt as Chrome lays it out (AppRow's natural
/// Nunito line is 24.55, so a list of five drifts 3pt from the design).
private struct ListRow<Tile: View, Name: View>: View {
    var detail: String
    var tone: HomeState.Tone
    var chevron: Bool
    @ViewBuilder var tile: Tile
    @ViewBuilder var name: Name

    var body: some View {
        HStack(spacing: 14) {
            tile.frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                name.sans(18, .heavy, 24.0 / 18).foregroundStyle(Color.okInk)
                Text(detail).sans(15, .regular, 1.35).foregroundStyle(tone.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if chevron { Chevron() }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(Color.okCard, in: CrayonShape())
        .overlay(CrayonShape().strokeBorder(Color.okLine, lineWidth: 2))
        .contentShape(CrayonShape())
    }
}

/// A board that scrolls when its content outgrows the phone, and otherwise fills it, so a
/// `Spacer` can push a button to the bottom. Padding is the board's, from the screen edges.
struct HomeScreen<Content: View>: View {
    var top: CGFloat = 56
    var side: CGFloat = 20
    var bottom: CGFloat = 26
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: spacing) { content }
                    .padding(.top, max(top, geo.safeAreaInsets.top + 4))
                    .padding(.horizontal, side)
                    .padding(.bottom, max(bottom, geo.safeAreaInsets.bottom - 8))
                    .frame(maxWidth: .infinity,
                           minHeight: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom,
                           alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .ignoresSafeArea(.container, edges: .vertical)
        }
        .background(Color.okPaper.ignoresSafeArea())
        .foregroundStyle(Color.okInk)
        .toolbar(.hidden, for: .navigationBar)
    }
}

extension Date {
    /// "7:15": the clock time without AM/PM, as the boards write it.
    var shortClock: String {
        let f = DateFormatter()
        f.locale = .current
        let twelveHour = (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "")
            .contains("a")
        f.dateFormat = twelveHour ? "h:mm" : "HH:mm"
        return f.string(from: self)
    }
}

// MARK: - Legacy

/// The 60 seconds before anything that weakens the gate takes effect, with a way out.
/// Legacy: still used by the old SettingsView; Home now shows its own "Off duty in" card.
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
        case .reason: return "New reason in \(left)"
        case .rules: return "Rule change in \(left)"
        }
    }

    private func keep(_ change: AppModel.Loosening) -> String {
        switch change {
        case .turnOff: return "Keep it on"
        case .apps, .sites: return "Keep them"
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
