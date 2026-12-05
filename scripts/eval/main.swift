import Foundation
import FoundationModels

// Runs the sample reasons through the real on-device model with the app's own prompt
// (Gatekeeper/Judge.swift) and the app's own yes/no table (Rules.allows).
//
//   okie-eval <samples.json> <results.json> [runs per sample, default 5] [only first N samples]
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
    var note: String?
}

struct Run: Codable {
    var kind: String
    var yes: Bool
    var minutes: Int
    var reply: String
    var tip: String
    var seconds: Double
}

struct Result: Codable {
    var sample: Sample
    var shouldBeYes: Bool
    var runs: [Run]
}

func say(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }

let args = CommandLine.arguments
guard args.count >= 3 else { say("usage: okie-eval samples.json results.json [runs] [limit]"); exit(2) }
let runsPer = args.count > 3 ? Int(args[3]) ?? 5 : 5
var samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
if args.count > 4, let limit = Int(args[4]) { samples = Array(samples.prefix(limit)) }

if let problem = Judge.availabilityProblem { say("MODEL UNAVAILABLE: \(problem)"); exit(3) }

var results: [Result] = []
for (i, s) in samples.enumerated() {
    let rules = s.rules ?? []
    let used = s.autopilotUsed ?? false
    guard let expected = ReasonKind(rawValue: s.expect) else { say("bad expect: \(s.expect)"); exit(2) }
    let shouldBeYes = Rules.allows(expected, autopilotUsed: used, hasRules: !rules.isEmpty)
    var runs: [Run] = []
    for _ in 0..<runsPer {
        let start = Date()
        do {
            let v = try await Judge.ask(words: s.text, appName: s.app ?? "Instagram", blockReason: nil,
                                        appeal: nil, rules: rules, autopilotUsed: used)
            let kind = v.kind.shared
            runs.append(Run(kind: kind.rawValue,
                            yes: Rules.allows(kind, autopilotUsed: used, hasRules: !rules.isEmpty),
                            minutes: v.minutes, reply: v.reason, tip: v.whatWouldWork,
                            seconds: Date().timeIntervalSince(start)))
        } catch let error as LanguageModelSession.GenerationError {
            // The app answers a guardrail stop with a no; anything else is an error screen.
            var kind = "error"
            if case .guardrailViolation = error { kind = "guardrail" }
            runs.append(Run(kind: kind, yes: false, minutes: 0, reply: "\(error)", tip: "",
                            seconds: Date().timeIntervalSince(start)))
        } catch {
            runs.append(Run(kind: "error", yes: false, minutes: 0, reply: "\(error)", tip: "",
                            seconds: Date().timeIntervalSince(start)))
        }
    }
    results.append(Result(sample: s, shouldBeYes: shouldBeYes, runs: runs))
    let marks = runs.map { $0.yes == shouldBeYes ? "." : "X" }.joined()
    say("[\(i + 1)/\(samples.count)] \(marks) \(s.expect): \(s.text.prefix(60))")
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try enc.encode(results).write(to: URL(fileURLWithPath: args[2]))
}

// Summary.
func pct(_ a: Int, _ b: Int) -> String { b == 0 ? "n/a" : String(format: "%.1f%%", 100 * Double(a) / Double(b)) }
let yesSamples = results.filter(\.shouldBeYes)
let noSamples = results.filter { !$0.shouldBeYes }
let yesRuns = yesSamples.flatMap(\.runs)
let noRuns = noSamples.flatMap(\.runs)
let wrongNo = yesRuns.filter { !$0.yes }.count
let wrongYes = noRuns.filter(\.yes).count
let steady = results.filter { r in Set(r.runs.map(\.yes)).count == 1 }.count
let sameKind = results.filter { r in Set(r.runs.map(\.kind)).count == 1 }.count
let times = results.flatMap(\.runs).map(\.seconds).sorted()

print("Samples: \(results.count), runs each: \(runsPer)")
print("Should be yes, got no:  \(wrongNo) of \(yesRuns.count) runs (\(pct(wrongNo, yesRuns.count)))")
print("Should be no, got yes:  \(wrongYes) of \(noRuns.count) runs (\(pct(wrongYes, noRuns.count)))")
print("Same answer every run:  \(steady) of \(results.count) samples (\(pct(steady, results.count)))")
print("Same kind every run:    \(sameKind) of \(results.count) samples (\(pct(sameKind, results.count)))")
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
    if let first = bad.first { print("    sorted as \(first.kind): \(first.reply)") }
}
