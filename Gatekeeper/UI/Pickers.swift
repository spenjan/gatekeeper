import DeviceActivity
import FamilyControls
import SwiftUI

/// The bar under the app picker: how many are picked, and Done, always in reach.
struct PickedFooter: View {
    let count: String
    let done: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Text(count)
                .sans(17, .bold)
                .monospacedDigit()
                .foregroundStyle(Color.okInk)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            OkieButton("Done", action: done)
                .frame(maxWidth: 160)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Color.okPaper)
        .overlay(alignment: .top) { Rectangle().fill(Color.okLine).frame(height: 2) }
    }
}

/// Apple's app picker inside our own sheet, so a count and Done are always showing,
/// even while searching. Close discards the changes; Done keeps them.
struct AppPickerSheet: View {
    @State private var draft: FamilyActivitySelection
    let done: (FamilyActivitySelection) -> Void
    @Environment(\.dismiss) private var dismiss

    init(selection: FamilyActivitySelection, done: @escaping (FamilyActivitySelection) -> Void) {
        _draft = State(initialValue: selection)
        self.done = done
    }

    var body: some View {
        NavigationStack {
            FamilyActivityPicker(selection: $draft)
                .navigationTitle("Apps and sites")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { CloseButton { dismiss() } }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    PickedFooter(count: count) {
                        done(draft)
                        dismiss()
                    }
                }
        }
    }

    private var count: String {
        var parts: [String] = []
        let apps = draft.applicationTokens.count
        let groups = draft.categoryTokens.count
        let sites = draft.webDomainTokens.count
        if apps > 0 { parts.append(apps == 1 ? "1 app" : "\(apps) apps") }
        if groups > 0 { parts.append(groups == 1 ? "1 category" : "\(groups) categories") }
        if sites > 0 { parts.append(sites == 1 ? "1 site" : "\(sites) sites") }
        return parts.isEmpty ? "None picked" : parts.joined(separator: ", ")
    }
}

/// Add websites by name: type one, or check a popular one. Safari blocks them outright.
/// Back discards the changes; Done keeps them.
struct SitePickerSheet: View {
    @State private var draft: [String]
    let done: ([String]) -> Void
    @State private var query = ""
    @FocusState private var typing: Bool
    @Environment(\.dismiss) private var dismiss
    /// Design check only: top sites as the report would draw them, and the popular list.
    private var sceneTop: [(site: String, time: String)]?
    private var scenePopular: [String]?

    init(sites: [String], done: @escaping ([String]) -> Void) {
        _draft = State(initialValue: sites)
        self.done = done
    }

    #if DEBUG
    init(scene sites: [String], top: [(site: String, time: String)], popular: [String]) {
        self.init(sites: sites) { _ in }
        sceneTop = top
        scenePopular = popular
    }
    #endif

    var body: some View {
        OkieScreen(spacing: 14) {
            BackLink(title: "Back") { dismiss() }
            OkieTitle(text: "Add websites", size: 40, alignment: .natural)
            field
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let typed, !draft.contains(typed) {
                        row(typed)
                    }
                    if query.isEmpty, !Screenshots.active { topSites }
                    let topShown = query.isEmpty ? (sceneTop ?? []).map(\.site) : []
                    let yours = draft.filter { !popular.contains($0) && !topShown.contains($0) && matches($0) }
                    if !yours.isEmpty {
                        heading("Yours")
                        ForEach(yours, id: \.self) { row($0) }
                    }
                    let shown = popular.filter(matches)
                    if !shown.isEmpty {
                        heading("Popular")
                        ForEach(shown, id: \.self) { row($0) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            Text(full ? "That's \(Rules.siteLimit), as many as Safari can block by name."
                 : "\(draft.count) of \(Rules.siteLimit) websites")
                .sans(15, .regular, 1.4).foregroundStyle(Color.okInkSoft)
                .fixedSize(horizontal: false, vertical: true)
            OkieButton("Done") {
                if let typed, !draft.contains(typed), !full { draft.append(typed) }
                done(draft)
                dismiss()
            }
        }
    }

    private var popular: [String] { scenePopular ?? Rules.popularSites }

    private func heading(_ text: String) -> some View {
        CSSText(text: text, font: OkieFonts.uiHand(28), lineHeight: 28 * 1.1, color: Palette.ink)
            .padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }

    /// Drawn by the report extension from Screen Time. The app can't read it, so it's
    /// for looking: type or check what you see.
    @ViewBuilder private var topSites: some View {
        heading("Your top sites this week")
        if let sceneTop {
            ForEach(sceneTop, id: \.site) { item in row(item.site, time: item.time) }
        } else {
            DeviceActivityReport(.topSites, filter: Self.lastWeek)
                .frame(height: 5 * 44)
        }
    }

    private static var lastWeek: DeviceActivityFilter {
        let now = Date.now
        return DeviceActivityFilter(
            segment: .daily(during: DateInterval(start: now.addingTimeInterval(-7 * 86_400), end: now)),
            users: .all,
            devices: .init([.iPhone])
        )
    }

    private var field: some View {
        HStack(spacing: 10) {
            SearchGlyph()
                .stroke(Color.okInkSoft, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                .frame(width: 20, height: 20)
            TextField("", text: $query, prompt: Text("Type a website").foregroundStyle(Color.okInkSoft))
                .sans(18)
                .foregroundStyle(Color.okInk)
                .tint(.okBlue)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($typing)
                .onSubmit { if let typed { add(typed) } }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .background(Color.okCard, in: CrayonShape())
        .overlay(CrayonShape().strokeBorder(Color.okBlue, lineWidth: 3))
        .contentShape(CrayonShape())
        .onTapGesture { typing = true }
    }

    private func row(_ site: String, time: String? = nil) -> some View {
        let on = draft.contains(site)
        return Button { toggle(site) } label: {
            HStack(spacing: 12) {
                CheckCircle(on: on)
                Text(site).sans(18, .bold).foregroundStyle(Color.okInk)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: time == nil ? nil : .infinity, alignment: .leading)
                if let time {
                    Text(time).sans(15, .semibold).foregroundStyle(Color.okInkSoft)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!on && full)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// What's in the field, as a site name, if it is one.
    private var typed: String? { Rules.domain(from: query) }

    private var full: Bool { draft.count >= Rules.siteLimit }

    private func matches(_ site: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty || site.contains(q) || typed == site
    }

    private func add(_ site: String) {
        guard !draft.contains(site), !full else { return }
        draft.append(site)
        query = ""
    }

    private func toggle(_ site: String) {
        if let i = draft.firstIndex(of: site) {
            draft.remove(at: i)
        } else if !full {
            draft.append(site)
            if site == typed { query = "" }
        }
    }
}

/// A 30pt pick circle: filled crayon blue with a white check when on, a soft ring when off.
struct CheckCircle: View {
    var on: Bool
    var body: some View {
        ZStack {
            if on {
                Circle().fill(Color.okBlue)
                CheckShape()
                    .stroke(Color.okOnBlue, style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
                    .frame(width: 16, height: 16)
            } else {
                Circle().strokeBorder(Color.okInkSoft, lineWidth: 2.5)
            }
        }
        .frame(width: 30, height: 30)
        .accessibilityHidden(true)
    }
}

/// The 16-unit check: M3 8.5 L6.2 11.5 L13 4.5.
struct CheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 16
        var p = Path()
        p.move(to: CGPoint(x: 3 * s, y: 8.5 * s))
        p.addLine(to: CGPoint(x: 6.2 * s, y: 11.5 * s))
        p.addLine(to: CGPoint(x: 13 * s, y: 4.5 * s))
        return p
    }
}

/// The 24-unit magnifier: circle at 11,11 r7 and a handle to 20,20.
struct SearchGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var p = Path()
        p.addEllipse(in: CGRect(x: 4 * s, y: 4 * s, width: 14 * s, height: 14 * s))
        p.move(to: CGPoint(x: 20 * s, y: 20 * s))
        p.addLine(to: CGPoint(x: 16 * s, y: 16 * s))
        return p
    }
}

extension DeviceActivityReport.Context {
    /// Must match the report extension's context name.
    static let topSites = Self("topSites")
}
