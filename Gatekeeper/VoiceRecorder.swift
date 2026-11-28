import AVFoundation
import Foundation
import Observation
import Speech

/// Live speech-to-text with the Speech framework, forced to on-device recognition.
@MainActor
@Observable
final class VoiceRecorder {
    var transcript = ""
    var isRecording = false
    var error: String?
    private var prefix = ""

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))

    func requestPermissions() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        if !speech || !mic {
            error = "Gatekeeper needs the microphone and speech recognition to hear your case. Turn them on in Settings."
        }
        return speech && mic
    }

    func start() {
        guard !isRecording else { return }
        guard let recognizer, recognizer.isAvailable else {
            error = "Speech recognition isn't available right now."
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            error = "On-device speech recognition isn't installed for English. Add it under Settings > General > Keyboard > Dictation."
            return
        }

        // Speech adds to whatever is already typed.
        let typed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        prefix = typed.isEmpty ? "" : typed + " "
        error = nil

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = true // never send audio to Apple's servers
            request.addsPunctuation = true

            let input = engine.inputNode
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0),
                             block: Self.tap(appendingTo: request))
            engine.prepare()
            try engine.start()

            self.request = request
            task = recognizer.recognitionTask(with: request, resultHandler: Self.resultHandler(for: self))
            isRecording = true
        } catch {
            self.error = "Couldn't start the microphone: \(error.localizedDescription)"
            teardown()
        }
    }

    func stop() {
        request?.endAudio()
        teardown()
    }

    private func teardown() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func handle(text: String?, finished: Bool) {
        if let text { transcript = prefix + text }
        if finished {
            task = nil
            if isRecording { teardown() }
        }
    }

    // Built outside the main actor: the audio tap and recognition callbacks run on
    // background queues, and main-actor-isolated closures would trip isolation checks.
    private nonisolated static func tap(appendingTo request: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        { buffer, _ in request.append(buffer) }
    }

    private nonisolated static func resultHandler(for recorder: VoiceRecorder) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { [weak recorder] result, error in
            let text = result?.bestTranscription.formattedString
            let finished = error != nil || (result?.isFinal ?? false)
            Task { @MainActor in recorder?.handle(text: text, finished: finished) }
        }
    }
}
