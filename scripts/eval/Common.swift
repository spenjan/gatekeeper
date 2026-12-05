import Foundation

// Shared by the two eval tools: the current prompt (new/main.swift) and the prompt as it
// was before reasons were sorted into kinds (old/main.swift).
//
//   <tool> <samples.json> <results.json> [runs per sample, default 5] [only first N samples]
//
// Two numbers matter:
//   1. How often a reason that should get a yes gets a no. Target: under 1 in 100.
//   2. How often the same sentence gets the same answer on every run.

struct Sample: Codable {
    var text: String
    /// The kind a person would call this: real, autopilot, nothing or brokeRule.
    var expect: String
    var app: String?
    /// House rules in force for this sample.
    var rules: [String]?
    /// True when an autopilot reason already got a yes this hour.
    var autopilotUsed: Bool?
    /// Local time of the ask, "2026-12-07T07:05", for rules about times and days.
    var when: String?
    var note: String?

    var date: Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return when.flatMap(f.date(from:)) ?? .now
    }

    /// What the policy says this sample should get.
    var shouldBeYes: Bool {
        switch expect {
        case "real": return true
        case "autopilot": return !(autopilotUsed ?? false)
        default: return false
        }
    }
}

struct Run: Codable {
    var kind: String
    var yes: Bool
    var minutes: Int
    var reply: String
    var tip: String
    var seconds: Double
    /// True when Okie treated it as an emergency. Nil for the old prompt.
    var urgent: Bool?
}

struct Result: Codable {
    var sample: Sample
    var shouldBeYes: Bool
    var runs: [Run]
}

func say(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }

func runAll(_ answer: (Sample) async throws -> Run) async throws {
    let args = CommandLine.arguments
    guard args.count >= 3 else { say("usage: <tool> samples.json results.json [runs] [limit]"); exit(2) }
    let runsPer = args.count > 3 ? Int(args[3]) ?? 5 : 5
    var samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
    if args.count > 4, let limit = Int(args[4]) { samples = Array(samples.prefix(limit)) }

    var results: [Result] = []
    for (i, s) in samples.enumerated() {
        var runs: [Run] = []
        for _ in 0..<runsPer {
            let start = Date()
            do {
                var run = try await answer(s)
                run.seconds = Date().timeIntervalSince(start)
                runs.append(run)
            } catch {
                // The app answers a guardrail stop with a no; anything else is an error screen.
                let kind = "\(error)".contains("guardrail") ? "guardrail" : "error"
                runs.append(Run(kind: kind, yes: false, minutes: 0, reply: "\(error)", tip: "",
                                seconds: Date().timeIntervalSince(start)))
            }
        }
        results.append(Result(sample: s, shouldBeYes: s.shouldBeYes, runs: runs))
        let marks = runs.map { $0.yes == s.shouldBeYes ? "." : "X" }.joined()
        say("[\(i + 1)/\(samples.count)] \(marks) \(s.expect): \(s.text.prefix(60))")
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try enc.encode(results).write(to: URL(fileURLWithPath: args[2]))
    }

    func pct(_ a: Int, _ b: Int) -> String { b == 0 ? "n/a" : String(format: "%.1f%%", 100 * Double(a) / Double(b)) }
    func wrong(_ rs: [Result]) -> (Int, Int) {
        var bad = 0, total = 0
        for r in rs {
            total += r.runs.count
            bad += r.runs.filter { $0.yes != r.shouldBeYes }.count
        }
        return (bad, total)
    }
    let real = wrong(results.filter { $0.sample.expect == "real" })
    let yes = wrong(results.filter(\.shouldBeYes))
    let no = wrong(results.filter { !$0.shouldBeYes })
    let steady = results.filter { r in Set(r.runs.map(\.yes)).count == 1 }.count
    func bare(_ s: String) -> String {
        Rules.clean(s).lowercased().trimmingCharacters(in: .punctuationCharacters)
    }
    var echoes = 0
    for r in results { echoes += r.runs.filter { bare($0.reply) == bare(r.sample.text) }.count }
    let allRuns = results.flatMap(\.runs)
    let times = allRuns.map(\.seconds).sorted()

    print("Samples: \(results.count), runs each: \(runsPer)")
    print("Real reason, got no:    \(real.0) of \(real.1) runs (\(pct(real.0, real.1)))")
    print("Should be yes, got no:  \(yes.0) of \(yes.1) runs (\(pct(yes.0, yes.1)))")
    print("Should be no, got yes:  \(no.0) of \(no.1) runs (\(pct(no.0, no.1)))")
    print("Same answer every run:  \(steady) of \(results.count) samples (\(pct(steady, results.count)))")
    print("Reply only repeats them: \(echoes) of \(allRuns.count) runs (\(pct(echoes, allRuns.count)))")
    let urgentWanted = results.filter { $0.sample.note == "urgent" }.flatMap(\.runs)
    let urgentOther = results.filter { $0.sample.note != "urgent" }.flatMap(\.runs)
    print("Urgent samples seen as urgent: \(urgentWanted.filter { $0.urgent == true }.count) of \(urgentWanted.count) runs")
    print("Ordinary samples seen as urgent: \(urgentOther.filter { $0.urgent == true }.count) of \(urgentOther.count) runs")
    print("Errors or guardrail:    \(allRuns.filter { $0.kind == "error" || $0.kind == "guardrail" }.count)")
    if !times.isEmpty { print(String(format: "Seconds per answer: median %.1f, slowest %.1f", times[times.count / 2], times.last!)) }
    for kind in ["real", "autopilot", "nothing", "brokeRule"] {
        let rs = results.filter { $0.sample.expect == kind }.flatMap(\.runs)
        var counts: [String: Int] = [:]
        for r in rs { counts[r.kind, default: 0] += 1 }
        let line = counts.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        print("Expected \(kind): \(line)")
    }
    print("\nMisses:")
    for r in results where r.runs.contains(where: { $0.yes != r.shouldBeYes }) {
        let bad = r.runs.filter { $0.yes != r.shouldBeYes }
        print("- [\(r.sample.expect), want \(r.shouldBeYes ? "yes" : "no"), \(bad.count)/\(r.runs.count) wrong] \(r.sample.text)")
        if let first = bad.first { print("    \(first.kind): \(first.reply)") }
    }
}
