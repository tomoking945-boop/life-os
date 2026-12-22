import Foundation
import Observation

struct QuickAddDocumentText: Sendable {
    static let characterLimit = 6_000

    let text: String
    let wasTruncated: Bool
    let notes: [String]

    init(lines: [String], notes: [String] = [], hasMoreText: Bool = false) {
        let joined = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let preview = joined.prefix(Self.characterLimit + 1)
        text = String(preview.prefix(Self.characterLimit))
        wasTruncated = hasMoreText || preview.count > Self.characterLimit
        self.notes = notes
    }
}

enum QuickAddPhotoRecognizer {
    static func importText(load: @MainActor () async throws -> Data?) async throws -> QuickAddDocumentText {
        let image: Data
        do {
            guard let data = try await load() else { throw ReceiptImageError.loadFailed }
            image = data
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ReceiptImageError.loadFailed
        }
        return try await recognize(image)
    }

    static func recognize(_ image: Data) async throws -> QuickAddDocumentText {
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
        return QuickAddDocumentText(lines: lines.map(\.text))
    }
}

@MainActor
@Observable
final class QuickAddDocumentInput {
    enum Phase { case idle, reading, review }
    enum Source {
        case photo, pdf

        var emptyMessage: String {
            switch self {
            case .photo: "写真の中に文字を見つけられませんでした。別の写真を選ぶか、手入力してください。"
            case .pdf: "PDFの中に文字を見つけられませんでした。別のPDFを選ぶか、手入力してください。"
            }
        }

        func message(for error: any Error) -> String {
            switch self {
            case .photo: ((error as? ReceiptImageError) ?? .unreadable).message
            case .pdf: ((error as? QuickAddPDFError) ?? .unreadable).message
            }
        }
    }

    private(set) var phase: Phase = .idle
    var draft = ""
    private(set) var notes: [String] = []
    private(set) var notice: String?
    var isActive: Bool { phase != .idle }
    var canUseDraft: Bool { phase == .review && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var task: Task<Void, Never>?
    private var requestID: UUID?

    @discardableResult
    func start(_ source: Source, read: @escaping @MainActor () async throws -> QuickAddDocumentText) -> Task<Void, Never>? {
        guard !isActive else { return nil }
        notice = nil
        phase = .reading
        let id = UUID()
        requestID = id

        let work = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let result = try await read()
                guard let self, self.requestID == id, !Task.isCancelled else { return }
                self.task = nil
                self.requestID = nil
                if result.text.isEmpty {
                    self.phase = .idle
                    self.notice = ([source.emptyMessage] + result.notes).joined(separator: "\n")
                } else {
                    self.draft = result.text
                    self.notes = result.notes
                    if result.wasTruncated {
                        self.notes.append("先頭\(QuickAddDocumentText.characterLimit.formatted())文字を表示しています。")
                    }
                    self.phase = .review
                }
            } catch {
                guard let self, self.requestID == id else { return }
                self.cancel()
                if !(error is CancellationError) {
                    self.notice = source.message(for: error)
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
        notes = []
        notice = nil
    }

    func takeDraft() -> String? {
        guard canUseDraft else { return nil }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        cancel()
        return text
    }
}
