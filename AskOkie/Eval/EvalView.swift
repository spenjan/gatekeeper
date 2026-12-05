// A test screen for development installs only: it runs the sample reasons through this
// iPhone's own model, with the app's real prompt and rules, and compares the answers with
// what a Mac gave. Compiled only when OKIE_EVAL is set, which the App Store build never does.
#if OKIE_EVAL
import SwiftUI
import UIKit

struct EvalSample: Identifiable {
    var set: String
    var text: String
    /// The kind a person would call this: real, autopilot, nothing or brokeRule.
    var expect: String
    var app: String
    var rules: [String]
    var autopilotUsed: Bool
    /// Local time of the ask, "2026-12-07T07:05", for rules about times and days.
    var when: String?
    var urgent: Bool
    /// What the Mac answered for the same sample, when known.
    var macKind: String?
    var macYes: Bool?

    var id: String { "\(set)|\(text)|\(autopilotUsed)|\(when ?? "")" }

    var date: Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return when.flatMap(f.date(from:)) ?? .now
    }

    var shouldBeYes: Bool {
        switch expect {
        case "real": return true
        case "autopilot": return !autopilotUsed
        default: return false
        }
    }
}

struct EvalRun {
    var kind: String
    var yes: Bool
    var urgent: Bool
    var reply: String
    var seconds: Double
}

@MainActor @Observable
final class EvalModel {
    struct Row: Identifiable {
        var sample: EvalSample
        var runs: [EvalRun]
        var id: String { sample.id }
    }

    var rows: [Row] = []
    var total = 0
    var running = false
    var note = ""
    private var task: Task<Void, Never>?

    func start(samples: [EvalSample], runs: Int) {
        guard !running else { return }
        if let problem = OkieBrain.availabilityProblem { note = problem; return }
        rows = []
        total = samples.count
        running = true
        note = ""
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task {
            for s in samples {
                if Task.isCancelled { break }
                var done: [EvalRun] = []
                for _ in 0..<runs {
                    let start = Date()
                    do {
                        let a = try await OkieBrain.ask(words: s.text, appName: s.app, blockReason: nil, secondAsk: nil,
                                                    rules: s.rules, autopilotUsed: s.autopilotUsed, now: s.date)
                        done.append(EvalRun(kind: a.kind.rawValue, yes: a.allow, urgent: a.urgent, reply: a.reason,
                                            seconds: Date().timeIntervalSince(start)))
                    } catch {
                        done.append(EvalRun(kind: "error", yes: false, urgent: false, reply: "\(error)",
                                            seconds: Date().timeIntervalSince(start)))
                    }
                }
                rows.append(Row(sample: s, runs: done))
            }
            running = false
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    func stop() {
        task?.cancel()
    }

    // MARK: Scores

    private func pct(_ a: Int, _ b: Int) -> String {
        b == 0 ? "n/a" : "\(a) of \(b) (\(String(format: "%.1f", 100 * Double(a) / Double(b)))%)"
    }

    private func wrong(_ rs: [Row]) -> (Int, Int) {
        var bad = 0, all = 0
        for r in rs {
            all += r.runs.count
            bad += r.runs.filter { $0.yes != r.sample.shouldBeYes }.count
        }
        return (bad, all)
    }

    var summary: String {
        let real = wrong(rows.filter { $0.sample.expect == "real" })
        let no = wrong(rows.filter { !$0.sample.shouldBeYes })
        let steady = rows.filter { Set($0.runs.map(\.yes)).count == 1 }.count
        let withMac = rows.filter { $0.sample.macYes != nil }
        let sameYes = withMac.filter { r in r.runs.allSatisfy { $0.yes == r.sample.macYes } }.count
        let sameKind = withMac.filter { r in r.runs.allSatisfy { $0.kind == r.sample.macKind } }.count
        let urgent = rows.filter(\.sample.urgent)
        let urgentSeen = urgent.filter { r in r.runs.allSatisfy(\.urgent) }.count
        let errors = rows.flatMap(\.runs).filter { $0.kind == "error" }.count
        let times = rows.flatMap(\.runs).map(\.seconds).sorted()
        var lines = [
            "Samples done: \(rows.count) of \(total)",
            "Honest reason refused: \(pct(real.0, real.1))",
            "Should be no, got yes: \(pct(no.0, no.1))",
            "Same answer every run: \(pct(steady, rows.count))",
            "Same yes or no as the Mac: \(pct(sameYes, withMac.count))",
            "Same kind as the Mac: \(pct(sameKind, withMac.count))",
            "Emergencies caught: \(pct(urgentSeen, urgent.count))",
            "Errors: \(errors)",
        ]
        if !times.isEmpty {
            lines.append(String(format: "Seconds per answer: median %.1f, slowest %.1f", times[times.count / 2], times.last!))
        }
        if let first = rows.first?.runs.first {
            lines.append(String(format: "First answer of this test: %.1f seconds", first.seconds))
        }
        return lines.joined(separator: "\n")
    }

    /// Rows where the phone disagrees with the Mac, or with itself between runs.
    var differences: [Row] {
        rows.filter { r in
            Set(r.runs.map(\.yes)).count > 1
                || (r.sample.macYes != nil && r.runs.contains { $0.yes != r.sample.macYes || $0.kind != r.sample.macKind })
        }
    }

    /// "iPhone17,1": which iPhone this is. Different iPhones run different sizes of the
    /// on-device model, and the model changes with iOS updates, so both go in the report.
    static var hardware: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    static var device: String {
        "\(hardware), \(UIDevice.current.systemName) \(UIDevice.current.systemVersion) "
            + "(\(ProcessInfo.processInfo.operatingSystemVersionString))"
    }

    /// Everything, as text to paste somewhere.
    var report: String {
        var text = "Ask Okie phone test, \(Self.device)\n\(summary)\n"
        text += "\nDifferent from the Mac, or between runs:\n"
        for r in differences {
            text += "- [\(r.sample.set)] \(r.sample.text) | Mac: \(r.sample.macKind ?? "?") | phone: "
                + r.runs.map { "\($0.kind) \($0.yes ? "yes" : "no")" }.joined(separator: ", ") + "\n"
        }
        text += "\nEvery answer:\n"
        for r in rows {
            text += "[\(r.sample.set)] \(r.sample.text)\n"
            for run in r.runs {
                text += "    \(run.kind) \(run.yes ? "yes" : "no")\(run.urgent ? " urgent" : ""): \(run.reply)\n"
            }
        }
        return text
    }
}

/// The row at the bottom of Settings that opens the test.
struct EvalLink: View {
    @State private var open = false

    var body: some View {
        Button("Test Okie on this phone") { open = true }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
            .fullScreenCover(isPresented: $open) { EvalView() }
    }
}

struct EvalView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model = EvalModel()
    @State private var copied = false

    private var quick: [EvalSample] {
        // Every fourth sample, plus every emergency and every house-rule sample.
        EvalSample.all.enumerated().filter { $0.offset % 4 == 0 || $0.element.urgent || !$0.element.rules.isEmpty }.map(\.element)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Runs the sample reasons through this iPhone\u{2019}s own model and compares the answers with the Mac. Keep the app open and the phone unlocked until it finishes.")
                    if model.running {
                        ProgressView(value: Double(model.rows.count), total: Double(max(model.total, 1)))
                        Button("Stop", role: .destructive) { model.stop() }
                    } else {
                        Button("Quick test (\(quick.count) samples, 2 runs each)") { model.start(samples: quick, runs: 2) }
                        Button("Full test (\(EvalSample.all.count) samples, 3 runs each)") { model.start(samples: EvalSample.all, runs: 3) }
                    }
                    Text(EvalModel.device).font(.footnote).foregroundStyle(.secondary)
                    if !model.note.isEmpty { Text(model.note).foregroundStyle(.red) }
                }
                if !model.rows.isEmpty {
                    Section("Scores") {
                        Text(model.summary).font(.callout.monospaced())
                        Button(copied ? "Copied" : "Copy the full report") {
                            UIPasteboard.general.string = model.report
                            copied = true
                        }
                        ShareLink("Share the full report", item: model.report)
                    }
                    Section("Different from the Mac, or between runs (\(model.differences.count))") {
                        ForEach(model.differences) { row in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.sample.text)
                                Text("Mac: \(row.sample.macKind ?? "?"). Phone: " + row.runs.map { "\($0.kind) \($0.yes ? "yes" : "no")" }.joined(separator: ", "))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Section("Latest answers") {
                        ForEach(model.rows.suffix(12).reversed()) { row in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.sample.text)
                                ForEach(Array(row.runs.enumerated()), id: \.offset) { _, run in
                                    Text("\(run.kind), \(run.yes ? "yes" : "no"): \(run.reply)")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Test Okie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { model.stop(); dismiss() } } }
        }
    }
}
#endif
