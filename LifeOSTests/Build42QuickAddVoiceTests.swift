import XCTest
@testable import LifeOS

final class Build42QuickAddVoiceTests: XCTestCase {
    @MainActor
    func testFinalTranscriptBecomesDraftOnlyAfterConfirmation() async throws {
        let capture = FakeQuickAddSpeechCapture()
        let voice = QuickAddVoiceInput(capture: capture)
        let store = LifeStore.empty()
        let viewModel = QuickAddViewModel(store: store)

        await voice.start()?.value
        XCTAssertNil(voice.start())
        XCTAssertEqual(capture.starts, 1)
        capture.report?(.transcript("牛乳", isFinal: false))
        XCTAssertNil(voice.takeTranscript())
        XCTAssertEqual(viewModel.inputText, "")

        voice.stop()
        XCTAssertEqual(voice.phase, .finishing)
        XCTAssertEqual(capture.finishes, 1)
        capture.report?(.transcript("牛乳とティッシュ", isFinal: true))
        XCTAssertEqual(voice.phase, .review)

        viewModel.appendVoiceTranscript(try XCTUnwrap(voice.takeTranscript()))
        XCTAssertEqual(viewModel.inputText, "牛乳とティッシュ")
        XCTAssertNotNil(viewModel.understanding)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertNil(voice.takeTranscript())
        XCTAssertEqual(voice.transcript, "")
    }

    @MainActor
    func testAppendingPreservesTypedDraftAndIgnoresBlankResult() {
        let viewModel = QuickAddViewModel(store: .empty())
        viewModel.inputText = "牛乳"
        viewModel.appendVoiceTranscript(" ティッシュ \n")
        viewModel.appendVoiceTranscript(" \n")
        XCTAssertEqual(viewModel.inputText, "牛乳\nティッシュ")
        XCTAssertEqual(viewModel.destination, .personal)
    }

    @MainActor
    func testCancelledRecognitionCannotChangeNextSession() async {
        let capture = FakeQuickAddSpeechCapture()
        let voice = QuickAddVoiceInput(capture: capture)
        await voice.start()?.value
        let oldReport = capture.report
        oldReport?(.transcript("破棄する内容", isFinal: false))
        voice.cancel()
        XCTAssertEqual(voice.phase, .idle)
        XCTAssertEqual(voice.transcript, "")
        XCTAssertGreaterThan(capture.cancellations, 0)

        await voice.start()?.value
        oldReport?(.transcript("古い結果", isFinal: true))
        XCTAssertEqual(voice.phase, .listening)
        XCTAssertEqual(voice.transcript, "")
        voice.cancel()
    }

    @MainActor
    func testCancellationDuringPreparationPreventsRecording() async {
        let capture = FakeQuickAddSpeechCapture()
        let voice = QuickAddVoiceInput(capture: capture)
        let preparation = voice.start()
        XCTAssertEqual(voice.phase, .preparing)
        voice.cancel()
        await preparation?.value
        XCTAssertEqual(voice.phase, .idle)
        XCTAssertEqual(capture.starts, 0)
        XCTAssertNil(voice.notice)
    }

    @MainActor
    func testDeniedAndUnsupportedNeverStartRecording() async {
        for error: QuickAddSpeechError in [.speechDenied, .microphoneDenied, .unavailable] {
            let capture = FakeQuickAddSpeechCapture()
            capture.preparationError = error
            let voice = QuickAddVoiceInput(capture: capture)
            await voice.start()?.value
            XCTAssertEqual(voice.phase, .idle)
            XCTAssertEqual(voice.notice, error.message)
            XCTAssertEqual(capture.starts, 0)
            XCTAssertNil(voice.takeTranscript())
        }
    }

    @MainActor
    func testInterruptionStopsMicrophoneAndOffersOnlyCapturedText() async {
        let capture = FakeQuickAddSpeechCapture()
        let voice = QuickAddVoiceInput(capture: capture)
        await voice.start()?.value
        capture.report?(.transcript("明日 歯医者", isFinal: false))
        voice.interrupted()
        XCTAssertEqual(capture.cancellations, 1)
        XCTAssertEqual(voice.phase, .review)
        XCTAssertEqual(voice.takeTranscript(), "明日 歯医者")
    }

    @MainActor
    func testEmptyResultReturnsToManualEntry() async {
        let capture = FakeQuickAddSpeechCapture()
        let voice = QuickAddVoiceInput(capture: capture)
        await voice.start()?.value
        capture.report?(.transcript(" \n", isFinal: true))
        XCTAssertEqual(voice.phase, .idle)
        XCTAssertNotNil(voice.notice)
        XCTAssertNil(voice.takeTranscript())
    }
}

@MainActor
private final class FakeQuickAddSpeechCapture: QuickAddSpeechCapture {
    var preparationError: QuickAddSpeechError?
    var report: (@MainActor @Sendable (QuickAddSpeechEvent) -> Void)?
    var starts = 0
    var finishes = 0
    var cancellations = 0

    func prepare() async throws {
        if let preparationError { throw preparationError }
    }

    func start(report: @escaping @MainActor @Sendable (QuickAddSpeechEvent) -> Void) throws {
        starts += 1
        self.report = report
    }

    func finish() { finishes += 1 }
    func cancel() { cancellations += 1 }
}
