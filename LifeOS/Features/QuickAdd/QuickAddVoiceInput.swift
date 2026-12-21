import AVFAudio
import Observation
import Speech

enum QuickAddSpeechError: Error {
    case unavailable, speechDenied, microphoneDenied, noInput

    var message: String {
        switch self {
        case .unavailable:
            "このiPhoneでは日本語の音声を端末内で認識できません。文字で入力してください。"
        case .speechDenied:
            "音声認識を使うには、iPhoneの設定で「くらしOS」の音声認識を許可してください。"
        case .microphoneDenied:
            "音声入力を使うには、iPhoneの設定で「くらしOS」のマイクを許可してください。"
        case .noInput:
            "マイクを使えませんでした。もう一度試すか、文字で入力してください。"
        }
    }
}

enum QuickAddSpeechEvent: Sendable {
    case transcript(String, isFinal: Bool)
    case failed
}

@MainActor
protocol QuickAddSpeechCapture: AnyObject {
    func prepare() async throws
    func start(report: @escaping @MainActor @Sendable (QuickAddSpeechEvent) -> Void) throws
    func finish()
    func cancel()
}

@MainActor
@Observable
final class QuickAddVoiceInput {
    enum Phase {
        case idle, preparing, listening, finishing, review
    }

    private(set) var phase: Phase = .idle
    private(set) var transcript = ""
    private(set) var notice: String?
    var isActive: Bool { phase != .idle }
    var isCapturing: Bool { phase == .listening || phase == .finishing }

    private let capture: any QuickAddSpeechCapture
    private var sessionID: UUID?
    private var preparation: Task<Void, Never>?
    private var timer: Task<Void, Never>?

    init(capture: any QuickAddSpeechCapture) {
        self.capture = capture
    }

    @discardableResult
    func start() -> Task<Void, Never>? {
        guard phase == .idle else { return nil }
        notice = nil
        phase = .preparing
        let id = UUID()
        sessionID = id
        let task = Task { [weak self, capture] in
            do {
                try Task.checkCancellation()
                try await capture.prepare()
                guard let self, self.sessionID == id, !Task.isCancelled else { return }
                try capture.start { [weak self] event in
                    self?.receive(event, sessionID: id)
                }
                self.phase = .listening
                self.timer = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(45))
                    guard !Task.isCancelled else { return }
                    self?.stop()
                }
            } catch {
                guard let self, self.sessionID == id, !Task.isCancelled else { return }
                self.cancel()
                self.notice = ((error as? QuickAddSpeechError) ?? .noInput).message
            }
        }
        preparation = task
        return task
    }

    func stop() {
        guard phase == .listening else { return }
        phase = .finishing
        timer?.cancel()
        capture.finish()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.showResult()
        }
    }

    func cancel() {
        tearDown()
        transcript = ""
        notice = nil
        phase = .idle
    }

    func interrupted() {
        guard isCapturing else { return }
        showResult(emptyNotice: "音声入力が中断されました。もう一度試すか、文字で入力してください。")
    }

    func takeTranscript() -> String? {
        guard phase == .review else { return nil }
        let text = transcript
        cancel()
        return text
    }

    private func receive(_ event: QuickAddSpeechEvent, sessionID: UUID) {
        guard self.sessionID == sessionID, isCapturing else { return }
        switch event {
        case let .transcript(text, isFinal):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { transcript = trimmed }
            if isFinal { showResult() }
        case .failed:
            let message = phase == .finishing ? nil : "音声を読み取れませんでした。もう一度試すか、文字で入力してください。"
            showResult(emptyNotice: message)
        }
    }

    private func showResult(emptyNotice: String? = nil) {
        tearDown()
        if transcript.isEmpty {
            phase = .idle
            notice = emptyNotice ?? "音声が聞き取れませんでした。もう一度試すか、文字で入力してください。"
        } else {
            phase = .review
        }
    }

    private func tearDown() {
        sessionID = nil
        preparation?.cancel()
        preparation = nil
        timer?.cancel()
        timer = nil
        capture.cancel()
    }
}

@MainActor
final class OnDeviceQuickAddSpeechCapture: QuickAddSpeechCapture {
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ja-JP"))
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var audioSessionActive = false

    func prepare() async throws {
        guard recognizer?.supportsOnDeviceRecognition == true else { throw QuickAddSpeechError.unavailable }
        let speechAllowed = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        try Task.checkCancellation()
        guard speechAllowed else { throw QuickAddSpeechError.speechDenied }
        let microphoneAllowed = await AVAudioApplication.requestRecordPermission()
        try Task.checkCancellation()
        guard microphoneAllowed else { throw QuickAddSpeechError.microphoneDenied }
    }

    func start(report: @escaping @MainActor @Sendable (QuickAddSpeechEvent) -> Void) throws {
        guard let recognizer, recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            throw QuickAddSpeechError.unavailable
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true)
        audioSessionActive = true

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw QuickAddSpeechError.noInput }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        self.request = request
        self.engine = engine
        Self.installTap(on: input, format: format, for: request)
        engine.prepare()
        try engine.start()
        recognition = Self.recognize(with: recognizer, request: request, report: report)
    }

    // Audio and speech callbacks run on framework queues, outside the main actor.
    nonisolated private static func installTap(on input: AVAudioInputNode, format: AVAudioFormat,
                                               for request: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { buffer, _ in
            request.append(buffer)
        }
    }

    nonisolated private static func recognize(with recognizer: SFSpeechRecognizer,
                                               request: SFSpeechAudioBufferRecognitionRequest,
                                               report: @escaping @MainActor @Sendable (QuickAddSpeechEvent) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal ?? false
            let failed = error != nil
            // Only the recognized text and flags cross back from the speech callback.
            Task { @MainActor in
                if let text { report(.transcript(text, isFinal: final)) }
                if failed { report(.failed) }
            }
        }
    }

    func finish() {
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            self.engine = nil
        }
        request?.endAudio()
        request = nil
        if audioSessionActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            audioSessionActive = false
        }
    }

    func cancel() {
        finish()
        recognition?.cancel()
        recognition = nil
    }
}
