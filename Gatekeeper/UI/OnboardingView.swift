import FamilyControls
import FoundationModels
import ManagedSettings
import SwiftUI
import UserNotifications

/// Okie says hi and shows how it goes. Shown once, before the paywall (or before setup
/// when there's already a subscription).
struct OkieIntro: View {
    static let seenKey = "okieIntroSeen"

    enum Step { case welcome, howItGoes }
    @State private var step: Step
    var done: () -> Void

    init(step: Step = .welcome, done: @escaping () -> Void) {
        _step = State(initialValue: step)
        self.done = done
    }

    var body: some View {
        switch step {
        case .welcome:
            OkieScreen(spacing: 18) {
                VStack(spacing: 16) {
                    OkieView(mood: .hello, width: 270)
                    OkieTitle(text: "Hi, I'm Okie", size: 52)
                    OkieLede(text: "I hold onto the apps that eat your day. Want one back? Just tell me why.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                OkieButton("Let's go") { step = .howItGoes }
            }
        case .howItGoes:
            OkieScreen(spacing: 22) {
                OkieTitle(text: "Here's how it goes", size: 44, alignment: .natural)
                row(.hello, "1. Tap a held app", "Okie pops up instead of the app.")
                row(.listening, "2. Tell Okie why", "Talk or type. A few words is plenty.")
                row(.okay, "3. Okie says okie", "Almost always. It gives you some time, and off you go.")
                row(.hmm, "Once in a while, hmm", "If it says no, you can ask once more, or use a free pass.")
                Spacer(minLength: 0)
                OkieButton("Next") { done() }
            }
        }
    }

    private func row(_ mood: OkieMood, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 14) {
            OkieView(mood: mood, width: 84)
            VStack(alignment: .leading, spacing: 2) {
                CSSText(text: title, font: OkieFonts.uiHand(24), lineHeight: 24 * 1.1, color: Palette.ink)
                    .exactLines(24 * 1.1)
                OkieText(text: detail, size: 16, lineHeight: 1.35, color: Palette.inkSoft)
                    .exactLines(16 * 1.35)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Setup after the paywall: Apple Intelligence, Screen Time, notifications, the apps to
/// hold, and why. Each permission gets one Okie screen right before the system asks,
/// and a screen for when it's off.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(OkieIntro.seenKey) private var introSeen = false

    enum Step: Equatable {
        case intelligence, screenTime, screenTimeOff, notifications, notificationsOff, apps, why
    }

    /// What Apple Intelligence is up to, as far as setup cares.
    enum Brain: Equatable {
        case ready
        case turnedOff
        case unavailable(String)

        static var now: Brain {
            switch SystemLanguageModel.default.availability {
            case .available, .unavailable(.modelNotReady): .ready
            case .unavailable(.appleIntelligenceNotEnabled): .turnedOff
            case .unavailable: .unavailable(Judge.availabilityProblem ?? "Apple Intelligence isn't available right now.")
            }
        }
    }

    @State private var step: Step = .intelligence
    @State private var brain = Brain.now
    @State private var picking = false
    @State private var draft = FamilyActivitySelection()
    @State private var why = ""
    @State private var showIntro = true
    @FocusState private var typing: Bool
    /// Design check only: stand-ins for the apps Screen Time would hand over.
    private var fixtureItems: [PickedItem]?
    private var fixtureBrain: Brain?

    init() {}

    #if DEBUG
    init(scene step: Step, brain: Brain = .ready, items: [PickedItem]? = nil, why: String = "") {
        _step = State(initialValue: step)
        _why = State(initialValue: why)
        _showIntro = State(initialValue: false)
        fixtureBrain = brain
        fixtureItems = items
    }
    #endif

    var body: some View {
        if showIntro, !introSeen {
            OkieIntro { introSeen = true }
        } else {
            content
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await recheck() } }
                }
                .familyActivityPicker(isPresented: $picking, selection: $draft)
                .onChange(of: picking) { _, open in
                    if !open { model.saveSelection(draft) }
                }
                .animation(.easeInOut(duration: 0.25), value: step)
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .intelligence:
            switch fixtureBrain ?? brain {
            case .ready:
                hero(dot: 0, mood: .thinking, title: "I think right on your phone",
                     lede: "I use Apple Intelligence, so what you tell me never leaves your phone.") {
                    OkieButton("Next") { step = .screenTime }
                }
            case .turnedOff:
                hero(dot: 0, mood: .hmm, title: "I need Apple Intelligence",
                     lede: "Turn it on in Settings, under Apple Intelligence & Siri, then come back.") {
                    OkieButton("Open Settings") { open(UIApplication.openSettingsURLString) }
                    OkieButton("Check again", kind: .text) { brain = .now }
                }
            case .unavailable(let problem):
                // Not on the boards: an iPhone without Apple Intelligence can't turn it on,
                // so it can still finish setup; Okie explains when someone asks.
                hero(dot: 0, mood: .hmm, title: "I need Apple Intelligence", lede: problem) {
                    OkieButton("Next") { step = .screenTime }
                    OkieButton("Check again", kind: .text) { brain = .now }
                }
            }
        case .screenTime:
            hero(dot: 1, mood: .listening, title: "Let me hold your apps",
                 lede: "Your iPhone will ask about Screen Time. I only use it to pause the apps you pick.") {
                OkieButton("Allow Screen Time") { Task { await askScreenTime() } }
            }
        case .screenTimeOff:
            hero(dot: 1, mood: .hmm, title: "I can't hold anything yet",
                 lede: "Screen Time is off for Okie. Turn it on in Settings, under Screen Time.") {
                OkieButton("Open Settings") { open(UIApplication.openSettingsURLString) }
                OkieButton("Check again", kind: .text) { Task { await askScreenTime() } }
            }
        case .notifications:
            hero(dot: 2, mood: .hello, title: "I talk in notifications",
                 lede: "When you tap an app I'm holding, I send you a note. Tap it and we'll talk.") {
                OkieButton("Allow notifications") {
                    Task { step = await model.requestNotifications() ? .apps : .notificationsOff }
                }
            }
        case .notificationsOff:
            hero(dot: 2, mood: .hmm, title: "I can't reach you",
                 lede: "Notifications are off. Turn them on in Settings, under Notifications, then Okie.") {
                OkieButton("Open Settings") { open(UIApplication.openNotificationSettingsURLString) }
                OkieButton("Check again", kind: .text) {
                    Task { if await model.notificationsAllowed() { step = .apps } }
                }
            }
        case .apps: apps
        case .why: whyScreen
        }
    }

    // MARK: Layout

    /// Step dots, Okie big in the middle with a title and a line, buttons at the bottom.
    private func hero<Buttons: View>(dot: Int, mood: OkieMood, title: String, lede: String,
                                     @ViewBuilder buttons: () -> Buttons) -> some View {
        OkieScreen(spacing: 18) {
            StepDots(current: dot, count: 4).frame(maxWidth: .infinity)
            VStack(spacing: 16) {
                OkieView(mood: mood, width: 250)
                OkieTitle(text: title, size: 46)
                OkieLede(text: lede)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            buttons()
        }
    }

    // MARK: Apps

    private var items: [PickedItem] {
        if let fixtureItems { return fixtureItems }
        let s = model.selection
        return s.applicationTokens.map(PickedItem.app).sorted { $0.id < $1.id }
            + s.webDomainTokens.map(PickedItem.site).sorted { $0.id < $1.id }
            + s.categoryTokens.map(PickedItem.category).sorted { $0.id < $1.id }
    }

    private var apps: some View {
        OkieScreen(spacing: 14) {
            StepDots(current: 3, count: 4).frame(maxWidth: .infinity)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    OkieTitle(text: "What should I hold?", size: 40, alignment: .natural)
                    OkieLede(text: "Pick the apps and sites that eat your time. You can change this any time.",
                             size: 18, alignment: .leading)
                    ForEach(items) { PickedRow(item: $0) }
                    OkieButton("Choose apps", kind: .secondary) {
                        draft = model.selection
                        picking = true
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            OkieButton("Next") { step = .why }
                .disabled(items.isEmpty)
        }
    }

    // MARK: Why

    private var whyScreen: some View {
        let many = fixtureItems.map { $0.count > 1 } ?? (items.count > 1)
        return OkieScreen(spacing: 18) {
            OkieSays(mood: .listening, text: many ? "Why are these on my list?" : "Why is this on my list?")
            TextField("", text: $why, prompt: Text("Tell Okie\u{2026}").foregroundStyle(Color.okInkSoft), axis: .vertical)
                .focused($typing)
                .sans(18, .regular, 1.35)
                .foregroundStyle(Color.okInk)
                .tint(.okBlue)
                .padding(.vertical, 14)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
                .background(Color.okCard, in: CrayonShape())
                .overlay(CrayonShape().strokeBorder(Color.okBlue, lineWidth: 3))
                .contentShape(CrayonShape())
                .onTapGesture { typing = true }
            OkieText(text: many ? "Okie keeps this in mind when you ask to open one."
                                : "Okie keeps this in mind when you ask to open it.",
                     size: 16, lineHeight: 1.4, color: Palette.inkSoft)
            Spacer(minLength: 0)
            OkieButton("Start") { start() }
        }
    }

    // MARK: Actions

    private func askScreenTime() async {
        step = await model.requestScreenTime() == nil && model.authorized ? .notifications : .screenTimeOff
    }

    /// Back from Settings: move on if what was off is on now.
    private func recheck() async {
        switch step {
        case .intelligence: brain = .now
        case .screenTimeOff:
            if AuthorizationCenter.shared.authorizationStatus == .approved {
                model.authorized = true
                step = .notifications
            }
        case .notificationsOff:
            if await model.notificationsAllowed() { step = .apps }
        default: break
        }
    }

    private func start() {
        typing = false
        let text = why.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            for app in model.gatedApps { model.setReason(text, for: app.key) }
        }
        model.setEnabled(true)
        model.finishOnboarding()
    }

    private func open(_ url: String) {
        if let url = URL(string: url) { UIApplication.shared.open(url) }
    }
}

/// One thing Okie will hold: an app, a site, or a whole category from Apple's picker.
enum PickedItem: Identifiable {
    case app(ApplicationToken)
    case site(WebDomainToken)
    case category(ActivityCategoryToken)
    /// Design check: a letter tile, a name and what it is.
    case standIn(name: String, color: UInt32, kind: String)

    var id: String {
        switch self {
        case .app(let t): "app.\(t.hashValue)"
        case .site(let t): "site.\(t.hashValue)"
        case .category(let t): "cat.\(t.hashValue)"
        case .standIn(let name, _, _): "demo.\(name)"
        }
    }
}

/// A picked app on a card: 44pt icon, name, "App" or "Website".
struct PickedRow: View {
    var item: PickedItem

    var body: some View {
        HStack(spacing: 14) {
            icon.frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                name.sans(18, .heavy).fixedSize(horizontal: false, vertical: true)
                Text(kind).sans(15, .regular, 1.35).foregroundStyle(Color.okInkSoft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Color.okInk)
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(Color.okCard, in: CrayonShape())
        .overlay(CrayonShape().strokeBorder(Color.okLine, lineWidth: 2))
    }

    @ViewBuilder private var icon: some View {
        switch item {
        case .app(let t): Label(t).labelStyle(.iconOnly).scaleEffect(44 / 28)
        case .site(let t): Label(t).labelStyle(.iconOnly).scaleEffect(44 / 28)
        case .category(let t): Label(t).labelStyle(.iconOnly).scaleEffect(44 / 28)
        case .standIn(let name, let color, _): AppTile(letter: String(name.prefix(1)), color: Color(hex: color))
        }
    }

    @ViewBuilder private var name: some View {
        switch item {
        case .app(let t): Label(t).labelStyle(.titleOnly)
        case .site(let t): Label(t).labelStyle(.titleOnly)
        case .category(let t): Label(t).labelStyle(.titleOnly)
        case .standIn(let name, _, _): Text(name)
        }
    }

    private var kind: String {
        switch item {
        case .app: "App"
        case .site: "Website"
        case .category: "Category"
        case .standIn(_, _, let kind): kind
        }
    }
}

extension View {
    /// CSSText rounds its whole height up to a point; CSS doesn't. Reports a height of exactly
    /// n lines so stacked rows don't drift.
    func exactLines(_ lineHeight: CGFloat) -> some View { ExactLines(lineHeight: lineHeight) { self } }
}

private struct ExactLines: Layout {
    var lineHeight: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let s = subviews[0].sizeThatFits(proposal)
        return CGSize(width: s.width, height: max(1, (s.height / lineHeight).rounded(.down)) * lineHeight)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}
