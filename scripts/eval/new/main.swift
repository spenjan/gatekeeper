import Foundation
import FoundationModels

// The current prompt: Gatekeeper/Judge.swift with Shared/Rules.swift.
if let problem = Judge.availabilityProblem { say("MODEL UNAVAILABLE: \(problem)"); exit(3) }
try await runAll { s in
    let a = try await Judge.ask(words: s.text, appName: s.app ?? "Instagram", blockReason: nil, appeal: nil,
                                rules: s.rules ?? [], autopilotUsed: s.autopilotUsed ?? false, now: s.date)
    return Run(kind: a.kind.rawValue, yes: a.allow, minutes: a.minutes, reply: a.reason,
               tip: a.whatWouldWork, seconds: 0, urgent: a.urgent)
}
