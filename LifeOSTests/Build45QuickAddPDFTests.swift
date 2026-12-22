import CoreGraphics
import PDFKit
import UIKit
import XCTest
@testable import LifeOS

final class Build45QuickAddPDFTests: XCTestCase {
    @MainActor
    func testSelectableTextReadsInPageOrderAndFileIsKeptIntact() async throws {
        let pdf = makePDF(pages: 2) { index in
            self.drawText(index == 0 ? "School notice" : "Bring the form")
        }
        try await withPDFFile { file in
            try pdf.write(to: file)
            let result = try await QuickAddPDFReader.read(file)
            XCTAssertEqual(result.text, "School notice\nBring the form")
            XCTAssertTrue(result.notes.isEmpty)
            XCTAssertEqual(try Data(contentsOf: file), pdf)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path), [file.lastPathComponent])
        }
    }

    @MainActor
    func testScannedPageWithoutTextUsesOnDeviceRecognition() async throws {
        let image = try XCTUnwrap(UIImage(data: WarrantyTestImages.text(["MEETING", "SHOPPING"])))
        let pdf = makePDF(pages: 1) { _ in
            image.draw(in: CGRect(x: 18, y: 24, width: 560, height: 200))
        }
        try await withPDFFile { file in
            try pdf.write(to: file)
            let result = try await QuickAddPDFReader.read(file)
            let rows = result.text.uppercased().split(separator: "\n")
            XCTAssertEqual(rows.count, 2)
            XCTAssertTrue(rows.first?.contains("MEETING") == true)
            XCTAssertTrue(rows.last?.contains("SHOPPING") == true)
        }
    }

    @MainActor
    func testPDFBeyondPageLimitShowsAPartialResult() async throws {
        let pdf = makePDF(pages: QuickAddPDFReader.pageLimit + 1) { index in
            self.drawText(index == QuickAddPDFReader.pageLimit ? "OMITTED" : "Page \(index + 1)")
        }
        try await withPDFFile { file in
            try pdf.write(to: file)
            let result = try await QuickAddPDFReader.read(file)
            XCTAssertEqual(result.text.split(separator: "\n").count, QuickAddPDFReader.pageLimit)
            XCTAssertFalse(result.text.contains("OMITTED"))
            XCTAssertFalse(result.notes.isEmpty)
        }
    }

    @MainActor
    func testUnreadableAndProtectedPDFsAreRejected() async throws {
        try await withPDFFile { file in
            try Data("not a PDF".utf8).write(to: file)
            await assertReadError(.unreadable, file)
            let protection = [
                kCGPDFContextOwnerPassword as String: "fixture-owner",
                kCGPDFContextUserPassword as String: "fixture-reader"
            ]
            let protectedPDF = makePDF(pages: 1, information: protection) { _ in
                self.drawText("Protected text")
            }
            XCTAssertEqual(PDFDocument(data: protectedPDF)?.isLocked, true, "検証用のPDFに保護がかかっている")
            try protectedPDF.write(to: file)
            await assertReadError(.protected, file)
        }
    }

    @MainActor
    func testOversizedFileIsRejectedBeforeParsing() async throws {
        try await withPDFFile { file in
            try Data().write(to: file)
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: UInt64(QuickAddPDFReader.byteLimit + 1))
            try handle.close()
            await assertReadError(.tooLarge, file)
        }
    }

    @MainActor
    func testPDFPreviewCanBeCancelledOrAcceptedWithoutSavingAnItem() async throws {
        let store = LifeStore.empty()
        let viewModel = QuickAddViewModel(store: store)
        viewModel.inputText = "前に入力した文章"
        viewModel.destination = .household
        let input = QuickAddDocumentInput()
        let text = QuickAddDocumentText(lines: ["案内", "集合 9時"], notes: ["一部を表示しています。"])
        let blank = QuickAddDocumentText(lines: [], notes: ["最初の10ページまでが対象です。"])
        await input.start(.pdf) { blank }?.value
        XCTAssertTrue(input.notice?.contains("最初の10ページまでが対象です。") == true)
        XCTAssertNil(input.takeDraft())

        await input.start(.pdf) { text }?.value
        XCTAssertEqual(input.notes, text.notes)
        input.cancel()
        XCTAssertEqual(viewModel.inputText, "前に入力した文章")
        XCTAssertNil(input.takeDraft())
        await input.start(.pdf) { text }?.value
        input.draft = "集合 9時"
        viewModel.appendImportedText(try XCTUnwrap(input.takeDraft()), destination: .initial)
        XCTAssertEqual(viewModel.inputText, "前に入力した文章\n集合 9時")
        XCTAssertEqual(viewModel.destination, .personal)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertTrue(store.inbox.isEmpty)
    }

    @MainActor
    private func makePDF(pages: Int, information: [String: Any] = [:], draw: (Int) -> Void) -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = information
        let bounds = CGRect(x: 0, y: 0, width: 600, height: 800)
        return UIGraphicsPDFRenderer(bounds: bounds, format: format).pdfData { context in
            for index in 0..<pages {
                context.beginPage()
                UIColor.white.setFill()
                context.cgContext.fill(bounds)
                draw(index)
            }
        }
    }

    @MainActor
    private func drawText(_ text: String) {
        (text as NSString).draw(at: CGPoint(x: 24, y: 24), withAttributes: [
            .font: UIFont.systemFont(ofSize: 28), .foregroundColor: UIColor.black
        ])
    }

    @MainActor
    private func withPDFFile(_ body: (URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(directory.appendingPathComponent("fixture.pdf"))
    }

    @MainActor
    private func assertReadError(_ expected: QuickAddPDFError, _ file: URL) async {
        do {
            _ = try await QuickAddPDFReader.read(file)
            XCTFail("\(expected)のPDFは取り込めない")
        } catch let error as QuickAddPDFError {
            XCTAssertEqual(error, expected)
        } catch {
            XCTFail("PDFのエラーが返る: \(error)")
        }
    }
}
