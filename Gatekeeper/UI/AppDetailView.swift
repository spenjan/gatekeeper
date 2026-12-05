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
            header(board)
            switch board.status {
            case .open:
                VStack(spacing: 10) {
                    OkieView(mood: .okay, width: 200)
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
                why(board.reason)
                if let last = board.last { lastTime(last) }
                Spacer(minLength: 0)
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

    // MARK: Pieces

    private func header(_ board: Board) -> some View {
        HStack(spacing: 16) {
            AppIcon(app: app, side: 64)
            VStack(alignment: .leading, spacing: 2) {
                if let name {
                    OkieTitle(text: name, size: 40, alignment: .natural)
                } else {
                    AppName(app: app, size: 40, weight: .semibold).hand(40)
                }
                let (line, tone) = statusLine(board)
                // The design asks for 700 but only loads 400/600/800, so it draws 800.
                OkieText(text: line, size: 16, weight: .heavy, color: tone)
            }
        }
    }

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
