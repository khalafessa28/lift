import AVFoundation
import Foundation
import Speech

/// Which language the voice input listens for — chosen apart from the app's language, because Apple's
/// speech recognizer hears one language at a time and can't tell them apart by itself (SPEC §14).
enum SpeechLanguage: String, CaseIterable, Identifiable, Sendable {
    /// Arabic when the app or the iPhone uses Arabic, otherwise English.
    case automatic = ""
    case arabic = "ar-SA"
    case english = "en-US"

    var id: String { rawValue }

    /// The language actually listened for.
    var resolved: SpeechLanguage {
        guard self == .automatic else { return self }
        let arabic = L10n.isArabic || Locale.preferredLanguages.contains { $0.hasPrefix("ar") }
        return arabic ? .arabic : .english
    }

    var locale: Locale { Locale(identifier: resolved.rawValue) }

    /// The language's own name, the same in both app languages so it's always recognisable.
    var nativeName: String {
        switch resolved {
        case .arabic: "العربية"
        default: "English"
        }
    }
}

/// Push-to-talk voice input for the assistant. Recognition is forced **on-device**
/// (`requiresOnDeviceRecognition`), so no audio or text leaves the iPhone (SPEC §8, §14).
@MainActor
@Observable
final class VoiceInput {
    enum Phase: Equatable {
        case idle, listening, finishing
    }

    private(set) var phase: Phase = .idle
    private(set) var transcript = ""
    /// Live input level 0…1 for the waveform and the orb.
    private(set) var level: Double = 0
    private(set) var problem: String?
    /// The language of the current (or last) listening.
    private(set) var language: SpeechLanguage = .automatic

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var onFinished: ((String) -> Void)?

    var isActive: Bool { phase != .idle }

    func toggle(language: SpeechLanguage, onFinished: @escaping (String) -> Void) async {
        if phase == .idle {
            await start(language: language, onFinished: onFinished)
        } else {
            finish()
        }
    }

    func start(language: SpeechLanguage, onFinished: @escaping (String) -> Void) async {
        problem = nil
        transcript = ""
        self.language = language.resolved
        self.onFinished = onFinished

        guard await Self.requestPermissions() else {
            problem = String(localized: "Allow the microphone and speech recognition in Settings to talk to the assistant.")
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: self.language.locale), recognizer.isAvailable,
              recognizer.supportsOnDeviceRecognition else {
            problem = String(localized: "Offline voice input in \(self.language.nativeName) isn't available on this iPhone yet. Hold the mic to switch language, or type.")
            return
        }

        do {
            try await Self.activateSession()

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            self.request = request

            let input = engine.inputNode
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0),
                             block: Self.makeTap(request: request, owner: self))
            engine.prepare()
            try engine.start()
            phase = .listening
            task = recognizer.recognitionTask(with: request, resultHandler: Self.makeResultHandler(owner: self))
        } catch {
            teardown()
            problem = String(localized: "The microphone couldn't start. Try again.")
        }
    }

    /// Stop listening and hand the text over once the recognizer settles.
    func finish() {
        guard phase == .listening else { return }
        phase = .finishing
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if phase == .finishing { deliver() }
        }
    }

    func cancel() {
        onFinished = nil
        teardown()
    }

    private func receive(text: String?, isFinal: Bool, failed: Bool) {
        if let text, !text.isEmpty { transcript = text }
        if isFinal || failed {
            if phase == .listening {
                engine.stop()
                engine.inputNode.removeTap(onBus: 0)
            }
            deliver()
        }
    }

    private func deliver() {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let callback = onFinished
        onFinished = nil
        teardown()
        if !text.isEmpty { callback?(text) }
    }

    private func teardown() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        task?.cancel()
        task = nil
        request = nil
        level = 0
        phase = .idle
        Self.deactivateSession()
    }

    // MARK: Audio session
    // AVAudioSession calls can block, so they run on their own serial queue: not the main thread (UI stays
    // responsive) and not Swift's shared concurrency threads (which must never block). Being serial, a
    // deactivation always finishes before the next activation.

    nonisolated private static let sessionQueue = DispatchQueue(label: "dev.personal.lift.audio-session",
                                                                qos: .userInitiated)

    nonisolated private static func activateSession() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            sessionQueue.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.record, mode: .measurement, options: .duckOthers)
                    try session.setActive(true, options: .notifyOthersOnDeactivation)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    nonisolated private static func deactivateSession() {
        sessionQueue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// Smoothed; a change too small to see isn't published, so views watching the level redraw less.
    fileprivate func setLevel(_ value: Double) {
        let next = level * 0.6 + value * 0.4
        if abs(next - level) >= 0.01 { level = next }
    }

    // MARK: Off-main callbacks (built outside the main actor so they don't inherit its isolation).

    nonisolated private static func makeTap(request: SFSpeechAudioBufferRecognitionRequest,
                                            owner: VoiceInput) -> AVAudioNodeTapBlock {
        nonisolated(unsafe) let request = request
        return { buffer, _ in
            request.append(buffer)
            let value = rms(buffer)
            Task { @MainActor in owner.setLevel(value) }
        }
    }

    nonisolated private static func makeResultHandler(owner: VoiceInput)
        -> @Sendable (SFSpeechRecognitionResult?, (any Error)?) -> Void {
        return { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in owner.receive(text: text, isFinal: isFinal, failed: failed) }
        }
    }

    nonisolated private static func rms(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += data[i] * data[i] }
        let rms = sqrt(sum / Float(buffer.frameLength))
        return min(1, Double(rms) * 12)
    }

    /// Nonisolated: the speech authorization callback arrives on a background queue, so its closure must not
    /// inherit the main actor (Swift 6 would stop the app on that mismatch).
    nonisolated private static func requestPermissions() async -> Bool {
        let speech = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
}
