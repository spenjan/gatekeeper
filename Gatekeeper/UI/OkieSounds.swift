import AVFoundation
import SwiftUI
import UIKit

/// How Okie sounds and feels (the design's "Okie-Sounds" board). Every sound is chalk on
/// a sidewalk: short, dry, never a chime. Sounds follow the silent switch (ambient audio)
/// and the "Okie's sounds" setting; taps follow the phone's own haptics setting.
enum OkieMoment: Equatable {
    /// Okie pops up: two soft chalk taps, one light tap.
    case popUp
    /// The mic turns on or off: one chalk tick, one light tap.
    case mic
    /// Okie is deciding: a quiet chalk scribble, looping until `OkieSounds.stopDeciding()`.
    case deciding
    /// Okie says yes: a bright two-note chalk squeak, a success double tap.
    case yes
    /// Okie says no: one low, soft thud, one slow warning bump.
    case no
    /// Two minutes left: two chalk ticks, two light taps.
    case twoMinutes
    /// Time's up: one soft knock, one medium tap.
    case timesUp
    /// Okie is napping: silence, no tap.
    case napping

    /// The sound file in the bundle (the same files notifications use), nil for silence.
    var file: String? {
        switch self {
        case .popUp: "hello"
        case .mic: "tick"
        case .deciding: "scribble"
        case .yes: "granted"
        case .no: "denied"
        case .twoMinutes: "ticks"
        case .timesUp: "knock"
        case .napping: nil
        }
    }
}

@MainActor
enum OkieSounds {
    private static var players: [String: AVAudioPlayer] = [:]
    private static var scribbling: AVAudioPlayer?

    /// Plays a moment's sound (if Okie's sounds are on) and its tap.
    static func play(_ moment: OkieMoment) {
        tap(moment)
        if moment == .deciding { startDeciding(); return }
        stopDeciding()
        guard SharedState.okieSounds, let file = moment.file, let player = player(file) else { return }
        player.currentTime = 0
        player.play()
    }

    /// The thinking scribble, looping quietly.
    static func startDeciding() {
        guard SharedState.okieSounds, scribbling == nil, let player = player("scribble") else { return }
        player.numberOfLoops = -1
        player.volume = 0.6
        player.currentTime = 0
        player.play()
        scribbling = player
    }

    static func stopDeciding() {
        scribbling?.stop()
        scribbling = nil
    }

    private static func tap(_ moment: OkieMoment) {
        switch moment {
        case .popUp, .mic:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .yes:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .no:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .twoMinutes:
            let light = UIImpactFeedbackGenerator(style: .light)
            light.impactOccurred()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { light.impactOccurred() }
        case .timesUp:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .deciding, .napping:
            break
        }
    }

    private static func player(_ name: String) -> AVAudioPlayer? {
        prepareSession()
        if let p = players[name] { return p }
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav"),
              let p = try? AVAudioPlayer(contentsOf: url) else { return nil }
        p.prepareToPlay()
        players[name] = p
        return p
    }

    /// Ambient: mixes with other audio and stays quiet on silent. Left alone while the
    /// mic is recording, so a tick never interrupts listening.
    private static func prepareSession() {
        let session = AVAudioSession.sharedInstance()
        guard session.category != .playAndRecord, session.category != .record else { return }
        if session.category != .ambient { try? session.setCategory(.ambient, options: [.mixWithOthers]) }
    }
}

extension View {
    /// Plays Okie's sound and tap for the moment `moment(value)` returns whenever `value` changes.
    func okieMoment<V: Equatable>(_ value: V, _ moment: @escaping (V) -> OkieMoment?) -> some View {
        onChange(of: value, initial: true) { _, new in
            if OkieScenes.current != nil { return }
            if let m = moment(new) { OkieSounds.play(m) } else { OkieSounds.stopDeciding() }
        }
        .onDisappear { OkieSounds.stopDeciding() }
    }
}
