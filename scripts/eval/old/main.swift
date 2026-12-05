import Foundation
import FoundationModels

// The prompt as it was before reasons were sorted into kinds (commit 2d0d864), for comparison.
// Built against that commit's Judge.swift and Rules.swift; see run.sh.
enum ReasonKind: String, Codable { case real, autopilot, nothing, brokeRule }

if let problem = Judge.availabilityProblem { say("MODEL UNAVAILABLE: \(problem)"); exit(3) }
try await runAll { s in
    let v = try await Judge.ask(words: s.text, appName: s.app ?? "Instagram", blockReason: nil, appeal: nil,
                                rules: s.rules ?? [], now: s.date)
    return Run(kind: v.allow ? "yes" : "no", yes: v.allow, minutes: v.minutes, reply: v.reason,
               tip: v.whatWouldWork, seconds: 0, urgent: nil)
}
