import Foundation
import Observation

struct QuickAddPhotoText {
    static let characterLimit = 6_000

    let text: String
    let wasTruncated: Bool

    init(lines: [String]) {
        let joined = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let preview = joined.prefix(Self.characterLimit + 1)
        text = String(preview.prefix(Self.characterLimit))
        wasTruncated = preview.count > Self.characterLimit
    }
}

enum QuickAddPhotoRecognizer {
    static func recognize(_ image: Data) async throws -> QuickAddPhotoText {
        try Task.checkCancellation()
        if let error = ReceiptTextRecognizer.validate(image) { throw error }

        let preparation = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            if let longestSide = ReceiptImagePreparer.longestSide(in: image), longestSide <= ReceiptImagePreparer.maxPixelSize {
                return image
            }
            // Preserve the whole image. A screenshot can contain unrelated groups of text.
            return try ReceiptImagePreparer.prepare(image, detectsDocument: false).data
        }
        let prepared = try await withTaskCancellationHandler {
            try await preparation.value
        } onCancel: {
            preparation.cancel()
        }
        try Task.checkCancellation()
        let lines = try await WarrantyTextRecognizer.recognizeLines(in: prepared)
        try Task.checkCancellation()
        return QuickAddPhotoText(lines: lines.map(\.text))
    }
}

@MainActor
@Observable
final class QuickAddPhotoInput {
    enum Phase { case idle, reading, review }

    private(set) var phase: Phase = .idle
    var draft = ""
    private(set) var wasTruncated = false
    private(set) var notice: String?
    var isActive: Bool { phase != .idle }
    var canUseDraft: Bool { phase == .review && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private let recognize: (Data) async throws -> QuickAddPhotoText
    private var task: Task<Void, Never>?
    private var requestID: UUID?

    init(recognize: @escaping (Data) async throws -> QuickAddPhotoText = QuickAddPhotoRecognizer.recognize) {
        self.recognize = recognize
    }

    @discardableResult
    func start(load: @escaping @MainActor () async throws -> Data?) -> Task<Void, Never>? {
        guard !isActive else { return nil }
        notice = nil
        phase = .reading
        let id = UUID()
        requestID = id

        let work = Task { [weak self, recognize] in
            do {
                try Task.checkCancellation()
                let image = try await Self.loadImage(load)
                try Task.checkCancellation()
                let result = try await recognize(image)
                guard let self, self.requestID == id, !Task.isCancelled else { return }
                self.task = nil
                self.requestID = nil
                if result.text.isEmpty {
                    self.phase = .idle
                    self.notice = "写真の中に文字を見つけられませんでした。別の写真を選ぶか、手入力してください。"
                } else {
                    self.draft = result.text
                    self.wasTruncated = result.wasTruncated
                    self.phase = .review
                }
            } catch {
                guard let self, self.requestID == id else { return }
                self.cancel()
                if !(error is CancellationError) {
                    self.notice = ((error as? ReceiptImageError) ?? .unreadable).message
                }
            }
        }
        task = work
        return work
    }

    func cancel() {
        requestID = nil
        task?.cancel()
        task = nil
        phase = .idle
        draft = ""
        wasTruncated = false
        notice = nil
    }

    func takeDraft() -> String? {
        guard canUseDraft else { return nil }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        cancel()
        return text
    }

    private static func loadImage(_ load: @MainActor () async throws -> Data?) async throws -> Data {
        do {
            if let data = try await load() { return data }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ReceiptImageError.loadFailed
        }
        throw ReceiptImageError.loadFailed
    }
}
