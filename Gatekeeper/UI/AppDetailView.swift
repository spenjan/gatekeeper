import FamilyControls
import ManagedSettings
import SwiftUI

/// One app's board, a tap from Home: what Okie's doing with it, why it holds it, what Okie
/// said last time, and asking for it. Open, it counts down the time left instead.
struct AppDetailView: View {
    let app: GatedApp

    /// What the board shows, worked out from the model (or handed in by a design scene).
    struct Board {
        var status: AppStatus
        var reason: String?
        var last: Ruling?
        /// Seconds left while it's open.
        var secondsLeft = 0
        var passesLeft = Rules.passesPerWindow
        /// Open on the free pass for everything (rather than Okie's yes for this app).
        var onPass = false
        /// Okie's yes can be taken back early ("Lock it now").
        var lockable = false
        /// How long Okie has kept it shut, all told.
        var keptOff: TimeInterval = 0
        /// Today: times you walked away from it, and times you asked for it.
        var walkedAway = 0
        var asked = 0
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private var fixture: Board?

    init(app: GatedApp) {
        self.app = app
    }

    #if DEBUG
    init(scene app: GatedApp, board: Board) {
        self.app = app
        fixture = board
    }
    #endif

    var body: some View {
        if let fixture {
            content(fixture)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                content(live(now: context.date))
            }
        }
    }

    private func live(now: Date) -> Board {
        let status = AppStatus.of(app, model: model, now: now)
        var board = Board(status: status, reason: model.blockReason(for: app.key),
                          last: model.rulings.last { $0.appKey == app.key && $0.outcome.isHearing },
                          passesLeft: model.passesLeft, onPass: model.livePass != nil)
        board.keptOff = BlockedTime.seconds(for: app.key, at: now)
        let today = model.rulings.filter { $0.appKey == app.key && Calendar.current.isDateInToday($0.at) }
        board.walkedAway = today.filter { $0.outcome == .walkedAway }.count
        board.asked = today.filter { $0.outcome.isHearing }.count
        if case .open(let until, _) = status {
            board.secondsLeft = max(0, Int(until.timeIntervalSince(now).rounded(.up)))
            board.lockable = app.token.flatMap { model.grant(for: $0) } != nil
        }
        return board
    }

    private var name: String? { app.knownName }

    @ViewBuilder private func content(_ board: Board) -> some View {
        HomeScreen(top: 52, spacing: 14) {
            BackLink(title: "Home") { dismiss() }
            switch board.status {
            case .open:
                hero(board)
                VStack(spacing: 4) {
                    Text("\(board.secondsLeft / 60):\(String(format: "%02d", board.secondsLeft % 60))")
                        .sans(64, .heavy, 1)
                        .monospacedDigit()
                        .foregroundStyle(Color.okGrass)
                    Text(board.onPass ? "left on your free pass" : "left on Okie's yes")
                        .sans(18)
                        .foregroundStyle(Color.okInkSoft)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                OkieButton(name.map { "Open \($0)" } ?? "Open it", kind: .open) { dismiss() }
                if board.onPass {
                    OkieButton("End it now", kind: .secondary) { model.endEverythingPass() }
                } else if board.lockable {
                    OkieButton("Lock it now", kind: .secondary) {
                        if let grant = app.token.flatMap({ model.grant(for: $0) }) { model.relock(grant) }
                    }
                }
            case .gated, .waiting, .gateOff:
                hero(board)
                tally(board)
                why(board.reason)
                if let last = board.last { lastTime(last) }
                Spacer(minLength: 8)
                if board.status != .gateOff {
                    OkieButton("Ask Okie") { model.plead(for: app) }
                    if board.passesLeft > 0 {
                        OkieButton("Use a free pass", kind: .text) {
                            model.standInPlea = .init(app: app, transcript: nil, step: .freePass)
                        }
                    }
                }
            }
        }
    }

    /// Okie with the app tucked under its arm, the app's name, and what Okie's doing with it.
    private func hero(_ board: Board) -> some View {
        let mood: OkieMood = switch board.status {
        case .waiting: .hmm
        case .gateOff: .napping
        case .open: .okay
        default: .hello
        }
        let (line, tone) = statusLine(board)
        return VStack(spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                OkieView(mood: mood, width: 160)
                    .padding(.trailing, 30)
                AppIcon(app: app, side: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.okPaper).padding(-4))
                    .rotationEffect(.degrees(8))
                    .offset(x: 0, y: 6)
            }
            Group {
                if let name {
                    OkieTitle(text: name, size: 40)
                } else {
                    AppName(app: app, size: 40, weight: .semibold).hand(40)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
            }
            OkieText(text: line, size: 15, weight: .heavy, color: tone, alignment: .center)
                .padding(.vertical, 6)
                .padding(.horizontal, 14)
                .background(Color(uiColor: tone).opacity(0.12), in: Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
    }

    /// How long it's been kept shut, and today's walk-aways and asks.
    private func tally(_ board: Board) -> some View {
        HStack(alignment: .top, spacing: 8) {
            number(Self.kept(board.keptOff), "kept off")
            number("\(board.walkedAway)", "walked away today")
            number("\(board.asked)", "asked today")
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .background(Color.okCard, in: CrayonShape())
        .overlay(CrayonShape().strokeBorder(Color.okLine, lineWidth: 2))
    }

    private func number(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).sans(24, .heavy, 32.0 / 24).monospacedDigit()
            OkieText(text: label, size: 14, lineHeight: 19.0 / 14, color: Palette.inkSoft, alignment: .center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// "3d 4h", "5h 12m", "40m".
    static func kept(_ seconds: TimeInterval) -> String {
        let m = Int(seconds) / 60
        let (d, h, min) = (m / 1440, (m % 1440) / 60, m % 60)
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(min)m" }
        return "\(min)m"
    }

    // MARK: Pieces

    private func statusLine(_ board: Board) -> (String, UIColor) {
        switch board.status {
        case .open: return (board.onPass ? "Open on your free pass" : "Open", Palette.grass)
        case .gateOff: return ("Open", Palette.inkSoft)
        case .waiting(let until): return ("Okie said not now \u{00B7} back at \(until.shortClock)", Palette.brick)
        case .gated: return ("Okie's holding it", Palette.inkSoft)
        }
    }

    private func why(_ reason: String?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("Why Okie holds it").sans(16, .heavy)
                Spacer(minLength: 0)
                Button {
                    model.editReason(for: app)
                } label: {
                    Text(reason == nil ? "Add" : "Change").sans(16, .heavy).underline()
                        .foregroundStyle(Color.okBlue)
                }
                .buttonStyle(.plain)
                .disabled(app.token == nil && OkieScenes.current == nil)
            }
            if let reason {
                CSSText(text: reason, font: OkieFonts.uiHand(22), lineHeight: 22 * 1.25, color: Palette.ink)
            } else {
                OkieText(text: "Tell Okie why, and it'll keep it in mind when you ask.",
                         size: 15, lineHeight: 1.35, color: Palette.inkSoft)
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.okCard, in: CrayonShape())
        .overlay(CrayonShape().strokeBorder(Color.okLine, lineWidth: 2))
    }

    private func lastTime(_ last: Ruling) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Last time").sans(16, .heavy)
            HStack(spacing: 12) {
                OkieView(mood: last.outcome == .denied ? .hmm : .okay, width: 70)
                VStack(alignment: .leading, spacing: 2) {
                    OkieText(text: last.verdict, size: 16, weight: .heavy,
                             color: last.outcome == .denied ? Palette.brick : Palette.grass)
                    OkieText(text: (last.words.isEmpty ? "" : "\"\(last.words)\" ") + last.at.dayAndClock,
                             size: 15, lineHeight: 1.35, color: Palette.inkSoft)
                }
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.okCard, in: CrayonShape())
        .overlay(CrayonShape().strokeBorder(Color.okLine, lineWidth: 2))
    }
}

extension Ruling {
    /// "Okie said yes · 15 min" or "Okie said no".
    var verdict: String {
        switch outcome {
        case .denied: return "Okie said no"
        case .freePass: return "Free pass \u{00B7} \(minutes) min"
        case .walkedAway: return "You walked away"
        case .granted: return minutes > 0 ? "Okie said yes \u{00B7} \(minutes) min" : "Okie said yes"
        }
    }
}

extension Date {
    /// "Today, 2:14 PM", "Yesterday, 2:14 PM", else "Nov 30, 2:14 PM".
    var dayAndClock: String {
        let cal = Calendar.current
        if cal.isDateInToday(self) { return "Today, \(clockTime)" }
        if cal.isDateInYesterday(self) { return "Yesterday, \(clockTime)" }
        return "\(formatted(.dateTime.month(.abbreviated).day())), \(clockTime)"
    }
}
