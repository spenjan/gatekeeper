import Foundation
import FoundationModels

// The current prompt: AskOkie/OkieBrain.swift with Shared/Rules.swift.
if let problem = OkieBrain.availabilityProblem { say("MODEL UNAVAILABLE: \(problem)"); exit(3) }
try await runAll { s in
    let a = try await OkieBrain.ask(words: s.text, appName: s.app ?? "Instagram", blockReason: nil, secondAsk: nil,
                                rules: s.rules ?? [], autopilotUsed: s.autopilotUsed ?? false, now: s.date)
    return Run(kind: a.kind.rawValue, yes: a.allow, minutes: a.minutes, reply: a.reason,
               tip: a.whatWouldWork, seconds: 0, urgent: a.urgent)
}
