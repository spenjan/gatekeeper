import DeviceActivity
import FamilyControls
import SwiftUI

/// The bar under both pickers: how many are picked, and Done, always in reach.
struct PickedFooter: View {
    let count: String
    let done: () -> Void

    var body: some View {
        HStack(spacing: Space.l) {
            Text(count)
                .font(TypeScale.words)
                .monospacedDigit()
                .foregroundStyle(Color.gkInk)
                .wraps()
            Spacer(minLength: Space.s)
            Button("Done", action: done)
                .buttonStyle(.ink)
                .frame(maxWidth: 160)
        }
        .padding(.horizontal, Space.xl)
        .padding(.top, Space.m)
        .padding(.bottom, Space.s)
        .background(Color.gkPaper)
        .overlay(alignment: .top) { Rectangle().fill(Color.gkRule).frame(height: 1) }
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

/// Sites by name: check popular ones, or type any site. Safari blocks them outright.
struct SitePickerSheet: View {
    @State private var draft: [String]
    let done: ([String]) -> Void
    @State private var query = ""
    @FocusState private var typing: Bool
    @Environment(\.dismiss) private var dismiss

    init(sites: [String], done: @escaping ([String]) -> Void) {
        _draft = State(initialValue: sites)
        self.done = done
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    field
                    if let typed, !draft.contains(typed) {
                        Button { add(typed) } label: {
                            HStack(spacing: Space.m) {
                                Image(systemName: "plus.square.fill").font(.system(size: 22))
                                Text("Add \(typed)").font(.system(size: 16, weight: .semibold)).wraps()
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(Color.gkInk)
                            .padding(Space.m)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .slip(padding: 0)
                        .disabled(full)
                    }
                    if full {
                        Text("That\u{2019}s \(Rules.siteLimit), as many as Safari can block by name.")
                            .font(TypeScale.footnote).foregroundStyle(Color.gkWaiting).wraps()
                    }
                    if query.isEmpty, !Screenshots.active { topSites }
                    let yours = draft.filter { !Rules.popularSites.contains($0) && matches($0) }
                    if !yours.isEmpty { list("Yours", yours) }
                    let popular = Rules.popularSites.filter(matches)
                    if !popular.isEmpty { list("Popular", popular) }
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .paperBackground()
            .navigationTitle("Sites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CloseButton { dismiss() } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                PickedFooter(count: draft.isEmpty ? "None picked" : draft.count == 1 ? "1 site" : "\(draft.count) sites") {
                    if let typed, !draft.contains(typed), !full { draft.append(typed) }
                    done(draft)
                    dismiss()
                }
            }
        }
    }

    /// Drawn by the report extension from Screen Time. The app can't read it, so it's
    /// for looking: type or check what you see.
    private var topSites: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            GroupLabel("Your top sites this week")
            DeviceActivityReport(.topSites, filter: Self.lastWeek)
                .frame(height: 5 * 44)
                .clipShape(.rect(cornerRadius: Space.slipRadius))
                .overlay(RoundedRectangle(cornerRadius: Space.slipRadius).stroke(Color.gkRule, lineWidth: 1))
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
        HStack(spacing: Space.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.gkInkSoft)
            TextField("Search or type a site", text: $query)
                .font(TypeScale.words)
                .foregroundStyle(Color.gkInk)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($typing)
                .onSubmit { if let typed { add(typed) } }
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .foregroundStyle(Color.gkInkSoft)
                    .accessibilityLabel("Clear")
            }
        }
        .slip(padding: Space.m)
    }

    private func list(_ title: String, _ sites: [String]) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            GroupLabel(title)
            VStack(spacing: 0) {
                ForEach(Array(sites.enumerated()), id: \.element) { index, site in
                    if index > 0 { Divider().overlay(Color.gkRule) }
                    row(site)
                }
            }
            .slip(padding: 0)
        }
    }

    private func row(_ site: String) -> some View {
        let on = draft.contains(site)
        return Button { toggle(site) } label: {
            HStack(spacing: Space.m) {
                Text(site)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.gkInk)
                    .multilineTextAlignment(.leading)
                    .wraps()
                Spacer(minLength: Space.s)
                Image(systemName: on ? "checkmark.square.fill" : "square")
                    .font(.system(size: 22))
                    .foregroundStyle(on ? Color.gkInk : Color.gkInkSoft)
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.m)
            .contentShape(.rect)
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
        if let i = draft.firstIndex(of: site) { draft.remove(at: i) } else if !full { draft.append(site) }
    }
}

extension DeviceActivityReport.Context {
    /// Must match the report extension's context name.
    static let topSites = Self("topSites")
}
