import Foundation
import PDFKit
import UIKit

enum QuickAddPDFError: Error, Equatable {
    case tooLarge, protected, unreadable

    var message: String {
        switch self {
        case .tooLarge: "25MBを超えるPDFは読み取れません。小さいPDFを選ぶか、手入力してください。"
        case .protected: "文字の取り出しが制限されているPDFは取り込めません。手入力できます。"
        case .unreadable: "PDFを開けませんでした。別のPDFを選ぶか、手入力してください。"
        }
    }
}

enum QuickAddPDFReader {
    static let byteLimit = 25 * 1024 * 1024
    static let pageLimit = 10
    private static let scanSize = CGSize(width: 1_800, height: 1_800)

    static func read(_ url: URL) async throws -> QuickAddDocumentText {
        let worker = Task.detached(priority: .userInitiated) {
            let data = try readFile(url)
            return try await text(in: data)
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private static func readFile(_ url: URL) throws -> Data {
        try Task.checkCancellation()
        guard url.isFileURL else { throw QuickAddPDFError.unreadable }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > byteLimit {
            throw QuickAddPDFError.tooLarge
        }

        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= byteLimit {
            try Task.checkCancellation()
            let count = min(byteLimit + 1 - data.count, 1_048_576)
            guard let chunk = try handle.read(upToCount: count), !chunk.isEmpty else { break }
            data.append(chunk)
        }
        if data.count > byteLimit { throw QuickAddPDFError.tooLarge }
        return data
    }

    private static func text(in data: Data) async throws -> QuickAddDocumentText {
        try Task.checkCancellation()
        guard let document = PDFDocument(data: data) else { throw QuickAddPDFError.unreadable }
        guard !document.isLocked, !document.isEncrypted, document.allowsCopying else { throw QuickAddPDFError.protected }
        let totalPages = document.pageCount
        guard totalPages > 0 else { throw QuickAddPDFError.unreadable }

        var pages: [String] = []
        var remaining = QuickAddDocumentText.characterLimit + 1
        var includesUnreadablePage = false
        for index in 0..<min(totalPages, pageLimit) {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else {
                includesUnreadablePage = true
                continue
            }
            let text = try await readPage(page)
            guard !text.isEmpty else {
                includesUnreadablePage = true
                continue
            }
            let excerpt = text.prefix(remaining)
            pages.append(String(excerpt))
            remaining -= excerpt.count
            if remaining == 0 { break }
        }
        var notes: [String] = []
        if totalPages > pageLimit { notes.append("最初の\(pageLimit)ページまでが対象です。") }
        if includesUnreadablePage { notes.append("一部のページで文字を読み取れませんでした。") }
        return QuickAddDocumentText(lines: pages, notes: notes, hasMoreText: remaining == 0)
    }

    private static func readPage(_ page: PDFPage) async throws -> String {
        let embedded = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard embedded.isEmpty else { return embedded }
        guard let image = autoreleasepool(invoking: { page.thumbnail(of: scanSize, for: .cropBox).pngData() }) else { return "" }
        do {
            let lines = try await WarrantyTextRecognizer.recognizeLines(in: image)
            try Task.checkCancellation()
            return lines.map(\.text).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return ""
        }
    }
}
