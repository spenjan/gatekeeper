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
    /// Microphone or speech recognition is turned off for Okie in Settings.
    var denied = false
    private var prefix = ""

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))

    /// True until iOS has asked about both the microphone and speech.
    var needsAsking: Bool {
        SFSpeechRecognizer.authorizationStatus() == .notDetermined
            || AVAudioApplication.shared.recordPermission == .undetermined
    }

    /// Reads whether either is turned off, without making iOS ask.
    func checkDenied() {
        let speech = SFSpeechRecognizer.authorizationStatus()
        denied = speech == .denied || speech == .restricted
            || AVAudioApplication.shared.recordPermission == .denied
    }

    func requestPermissions() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        denied = !speech || !mic
        return speech && mic
    }

    func start() {
        guard !isRecording else { return }
        guard let recognizer, recognizer.isAvailable else {
            error = "Talking isn't working right now. Type it instead."
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            error = "To talk to Okie, add English dictation in Settings > General > Keyboard > Dictation."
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
            self.error = "The mic didn't start. Type it instead."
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
