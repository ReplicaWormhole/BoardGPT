import AVFoundation
import Speech
import SwiftUI

@MainActor @Observable
final class ComposerDictation {
    private var engine: AVAudioEngine?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var attempt: UUID?
    private var tapped = false
    private var audioActive = false

    var active: Bool { attempt != nil }

    func start(onText: @escaping (String) -> Void, onError: @escaping (String) -> Void) async {
        guard !active else { return }
        let id = UUID()
        attempt = id
        guard let recognizer = SFSpeechRecognizer(), recognizer.supportsOnDeviceRecognition else {
            stop()
            onError("On-device dictation is unavailable for the current language.")
            return
        }
        let permission = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard attempt == id else { return }
        guard permission == .authorized else {
            stop()
            onError("Allow Speech Recognition in Settings to use dictation.")
            return
        }
        let microphone = await AVAudioApplication.requestRecordPermission()
        guard attempt == id else { return }
        guard microphone, recognizer.isAvailable else {
            stop()
            onError(microphone ? "Dictation is currently unavailable." : "Allow Microphone access in Settings to use dictation.")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
            audioActive = true
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            self.recognizer = recognizer
            self.request = request
            let engine = AVAudioEngine()
            self.engine = engine
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.sampleRate > 0 else {
                stop()
                onError("No microphone input is available.")
                return
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
            tapped = true
            try engine.start()
            task = recognizer.recognitionTask(with: request) { [weak self] result, failure in
                let text = result?.bestTranscription.formattedString
                let finished = result?.isFinal == true
                let failed = failure != nil
                Task { @MainActor in
                    guard let self, self.attempt == id else { return }
                    if let text, !text.isEmpty { onText(text) }
                    if finished || failed { self.stop() }
                    if failed { onError("Dictation stopped. Your draft is still available.") }
                }
            }
        } catch {
            stop()
            onError("BoardGPT couldn’t start dictation.")
        }
    }

    func stop() {
        guard attempt != nil || engine != nil || audioActive else { return }
        attempt = nil
        engine?.stop()
        if tapped {
            engine?.inputNode.removeTap(onBus: 0)
            tapped = false
        }
        engine = nil
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        recognizer = nil
        if audioActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            audioActive = false
        }
    }
}
