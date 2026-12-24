import AVFoundation
import Foundation
import Speech

@MainActor
final class VoiceController: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var isHolding = false
    @Published var transcript = "" {
        didSet { rememberActivePreview() }
    }
    @Published private(set) var previewIsSent = false
    @Published private(set) var previewMode: TextInsertMode = .type
    @Published private(set) var statusText = "Hold to Speak"
    @Published var lastError: String?
    @Published private(set) var activeHistoryID: UUID?

    private let connection: ConnectionManager
    private let history: PreviewHistoryStore
    private var audioEngine: AVAudioEngine?
    private let stream = RecognitionStream()
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private var holdActive = false
    /// True while the previous hold is still finishing, so a new hold cannot overlap it.
    private var finishing = false
    private var generation = 0
    private var latestTranscript = ""
    /// Preview text when this hold began. Insert adds to it. Replace swaps it out only after new speech arrives.
    private var baseTranscript = ""
    private var baseMode: TextInsertMode = .type
    /// Text shown live while listening. Insert keeps the existing preview. Replace shows only the new words.
    private var prefixTranscript = ""
    private var isFinal = false
    private var tapInstalled = false

    init(connection: ConnectionManager, history: PreviewHistoryStore) {
        self.connection = connection
        self.history = history
    }

    private func speechRecognizer() -> SFSpeechRecognizer? {
        if let recognizer { return recognizer }
        let created = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer()
        recognizer = created
        return created
    }

    private func engine() -> AVAudioEngine {
        if let audioEngine { return audioEngine }
        let created = AVAudioEngine()
        audioEngine = created
        return created
    }

    func beginHold(append: Bool = false) {
        guard !holdActive, !finishing else { return }
        holdActive = true
        isHolding = true
        statusText = "Listening…"
        generation += 1
        let existing = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        baseTranscript = existing
        baseMode = existing.isEmpty ? .type : previewMode
        prefixTranscript = append && !existing.isEmpty ? existing : ""
        if !append || existing.isEmpty {
            activeHistoryID = nil
        }
        connection.sendMute(true)
        Task { await start() }
    }

    func endHold(mode: TextInsertMode = .type) {
        guard holdActive || isListening else { return }
        holdActive = false
        isHolding = false
        finishing = true
        Task {
            await finish(send: true, mode: mode)
            finishing = false
        }
    }

    func cancel() {
        holdActive = false
        isHolding = false
        finishing = true
        Task {
            await finish(send: false, mode: .type)
            finishing = false
        }
    }

    func dismissSentPreview() {
        // Drop any in-flight recognition so a late result cannot put the sent text back.
        generation += 1
        holdActive = false
        isHolding = false
        resetRecognition()
        // Drop the sent flag before clearing the words so an empty edit cannot
        // rewrite the history item, and Clear can leave with the preview.
        previewIsSent = false
        transcript = ""
        latestTranscript = ""
        baseTranscript = ""
        baseMode = .type
        prefixTranscript = ""
        previewMode = .type
        activeHistoryID = nil
        statusText = "Hold to Speak"
    }

    func openHistoryItem(_ item: PreviewHistoryItem) {
        rememberActivePreview()
        generation += 1
        holdActive = false
        isHolding = false
        resetRecognition()
        activeHistoryID = item.id
        previewMode = item.insertMode
        previewIsSent = true
        transcript = item.text
        latestTranscript = item.text
        statusText = "Hold to Speak"
    }

    @discardableResult
    func commitPreview() -> Bool {
        guard previewIsSent else { return false }
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            dismissSentPreview()
            return false
        }
        guard connection.sendText(trimmed, mode: previewMode) else { return false }
        dismissSentPreview()
        return true
    }

    private func start() async {
        let startGeneration = generation
        lastError = nil
        previewIsSent = false
        // Replace keeps the old preview on screen until new words arrive.
        transcript = prefixTranscript.isEmpty ? baseTranscript : prefixTranscript
        latestTranscript = ""
        isFinal = false

        let speech = await speechAuthorized()
        guard startGeneration == generation, holdActive else { return }
        guard speech else {
            lastError = "Speech recognition permission is required."
            statusText = "Permission needed"
            abortStart()
            return
        }

        let microphone = await microphoneAuthorized()
        guard startGeneration == generation, holdActive else { return }
        guard microphone else {
            lastError = "Microphone permission is required."
            statusText = "Permission needed"
            abortStart()
            return
        }

        guard let recognizer = speechRecognizer(), recognizer.isAvailable else {
            lastError = "Speech recognition is not available right now."
            statusText = "Unavailable"
            abortStart()
            return
        }

        resetRecognition()
        stopEngine()

        do {
            try activateSession()
        } catch {
            lastError = "Could not start the microphone."
            statusText = "Mic error"
            abortStart()
            return
        }

        guard startGeneration == generation, holdActive else { return }

        guard await waitForInputFormat() else {
            lastError = "No microphone is available."
            statusText = "Mic error"
            abortStart()
            return
        }
        guard startGeneration == generation, holdActive else { return }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        stream.request = request

        let audioEngine = engine()
        let input = audioEngine.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [stream] buffer, _ in
            stream.append(buffer)
        }
        tapInstalled = true

        audioEngine.prepare()
        guard startGeneration == generation, holdActive else {
            stopEngine()
            return
        }
        do {
            try audioEngine.start()
        } catch {
            lastError = "Could not start audio capture."
            statusText = "Mic error"
            abortStart()
            stopEngine()
            return
        }
        guard startGeneration == generation, holdActive else {
            stopEngine()
            return
        }

        isListening = true
        isHolding = true
        statusText = "Listening…"

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self, self.generation == startGeneration else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    self.latestTranscript = text
                    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, self.prefixTranscript.isEmpty {
                        self.transcript = self.baseTranscript
                    } else {
                        self.transcript = Self.joined(self.prefixTranscript, text)
                    }
                    if result.isFinal {
                        self.isFinal = true
                    }
                }
                if error != nil, !self.latestTranscript.isEmpty || !self.isListening {
                    self.isFinal = true
                } else if error != nil, self.isListening, self.latestTranscript.isEmpty {
                    self.lastError = "Could not transcribe speech."
                }
            }
        }
    }

    private func finish(send: Bool, mode: TextInsertMode) async {
        let currentGeneration = generation
        let hadRequest = stream.request != nil
        isListening = false
        isHolding = false
        connection.sendMute(false)

        guard send else {
            generation += 1
            stream.endAudio()
            stopEngine()
            resetRecognition()
            statusText = "Hold to Speak"
            restoreBaseOrClear()
            return
        }

        if !hadRequest && latestTranscript.isEmpty {
            generation += 1
            statusText = lastError == nil ? "Hold to Speak" : "Try again"
            restoreBaseOrClear()
            return
        }

        statusText = "Transcribing…"
        try? await Task.sleep(for: .milliseconds(250))
        guard currentGeneration == generation else { return }

        stream.endAudio()
        stopEngine()

        let text = await waitForBestTranscript(generation: currentGeneration)
        guard currentGeneration == generation else { return }
        // A final recognition result can arrive after this returns. Ignore it so it
        // cannot replace an Insert that already added onto the existing preview.
        generation += 1
        resetRecognition()

        if let composed = Self.composedPreview(base: baseTranscript, baseMode: baseMode, spoken: text, mode: mode) {
            transcript = composed.text
            previewMode = composed.mode
            previewIsSent = true
            rememberActivePreview()
            baseTranscript = ""
            prefixTranscript = ""
            statusText = "Hold to Speak"
        } else {
            statusText = lastError == nil ? "Hold to Speak" : "Try again"
            restoreBaseOrClear()
        }
    }

    /// Insert adds the new speech to the preview and sends it as an insert.
    /// Replace swaps the preview for the new speech and sends it as a replace.
    /// Silence keeps the preview that was already there.
    static func composedPreview(
        base: String,
        baseMode: TextInsertMode,
        spoken: String,
        mode: TextInsertMode
    ) -> (text: String, mode: TextInsertMode)? {
        let head = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        if tail.isEmpty {
            guard !head.isEmpty else { return nil }
            return (head, baseMode)
        }
        if mode == .replace {
            return (tail, .replace)
        }
        return (joined(head, tail), .type)
    }

    private func restoreBaseOrClear() {
        if !baseTranscript.isEmpty {
            transcript = baseTranscript
            previewMode = baseMode
            previewIsSent = true
            rememberActivePreview()
        } else if !previewIsSent {
            transcript = ""
            latestTranscript = ""
        }
        baseTranscript = ""
        prefixTranscript = ""
    }

    private static func joined(_ prefix: String, _ next: String) -> String {
        let head = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = next.trimmingCharacters(in: .whitespacesAndNewlines)
        if head.isEmpty { return tail }
        if tail.isEmpty { return head }
        return head + " " + tail
    }

    private func waitForBestTranscript(generation: Int) async -> String {
        var last = latestTranscript
        var stableTicks = 0
        for _ in 0..<50 {
            guard generation == self.generation else { return latestTranscript }
            if isFinal {
                return latestTranscript
            }
            if !latestTranscript.isEmpty {
                if latestTranscript == last {
                    stableTicks += 1
                    if stableTicks >= 8 { return latestTranscript }
                } else {
                    last = latestTranscript
                    stableTicks = 0
                }
            }
            try? await Task.sleep(for: .milliseconds(80))
        }
        return latestTranscript
    }

    private func waitForInputFormat() async -> Bool {
        if hasUsableInputFormat() { return true }
        for _ in 0..<8 {
            engine().prepare()
            try? await Task.sleep(for: .milliseconds(25))
            if hasUsableInputFormat() { return true }
        }
        return hasUsableInputFormat()
    }

    private func hasUsableInputFormat() -> Bool {
        let input = engine().inputNode
        let formats = [input.inputFormat(forBus: 0), input.outputFormat(forBus: 0)]
        return formats.contains { $0.sampleRate > 0 && $0.channelCount > 0 }
    }

    private func activateSession() throws {
        let session = AVAudioSession.sharedInstance()
        if session.category == .playAndRecord, session.mode == .measurement {
            try session.setActive(true)
            return
        }
        let attempts: [(AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)] = [
            (.playAndRecord, .measurement, [.duckOthers, .defaultToSpeaker]),
            (.record, .measurement, .duckOthers),
            (.playAndRecord, .default, [.duckOthers, .defaultToSpeaker]),
            (.record, .default, .duckOthers)
        ]
        var lastError: Error?
        for (category, mode, options) in attempts {
            do {
                try session.setCategory(category, mode: mode, options: options)
                try session.setActive(true)
                return
            } catch {
                lastError = error
            }
        }
        throw lastError ?? NSError(domain: "OpenPointer", code: 1)
    }

    private func rememberActivePreview() {
        guard previewIsSent, !isListening, !isHolding else { return }
        activeHistoryID = history.upsert(id: activeHistoryID, text: transcript, mode: previewMode)
    }

    private func abortStart() {
        holdActive = false
        isHolding = false
        connection.sendMute(false)
        restoreBaseOrClear()
    }

    private func stopEngine() {
        guard let audioEngine else { return }
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
    }

    private func resetRecognition() {
        task?.cancel()
        task = nil
        stream.request = nil
        isFinal = false
    }

    private func speechAuthorized() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .denied, .restricted:
            return false
        default:
            return await requestSpeechAuthorization()
        }
    }

    private func microphoneAuthorized() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        default:
            return await requestMicrophoneAuthorization()
        }
    }

    private func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private func requestMicrophoneAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}

private final class RecognitionStream: @unchecked Sendable {
    private let lock = NSLock()
    private var boxed: SFSpeechAudioBufferRecognitionRequest?

    var request: SFSpeechAudioBufferRecognitionRequest? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return boxed
        }
        set {
            lock.lock()
            boxed = newValue
            lock.unlock()
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        boxed?.append(buffer)
        lock.unlock()
    }

    func endAudio() {
        lock.lock()
        boxed?.endAudio()
        lock.unlock()
    }
}
