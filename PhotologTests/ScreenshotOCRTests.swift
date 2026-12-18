import XCTest
@testable import Photolog

final class ScreenshotOCRTests: XCTestCase {
    func testThumbnailPreferenceAndTemporaryZoom() {
        XCTAssertEqual(Theme.Layout.ocrThumbnailSize, 200)
        XCTAssertEqual(Theme.Layout.thumbnailSize(preference: 170, adjustment: nil), 170)
        XCTAssertEqual(Theme.Layout.thumbnailSize(preference: 170, adjustment: 215), 215)
        XCTAssertEqual(Theme.Layout.thumbnailSize(preference: 0, adjustment: nil), 80)
        XCTAssertEqual(Theme.Layout.thumbnailSize(preference: 300, adjustment: nil), 240)
    }

    func testMissingContentDirectoryReportsTheFolderAndDoesNotCreateIt() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertThrowsError(try ScreenshotOCRDocument.write(text: "Text", filename: "IMG.PNG", date: Date(), directory: directory)) { error in
            XCTAssertTrue(error.localizedDescription.contains(directory.path))
            XCTAssertTrue(error.localizedDescription.contains("Settings → Blog"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testPaddleResponseParsesMarkdownAndReportsErrors() throws {
        let valid = Data(##"{"errorCode":0,"result":{"layoutParsingResults":[{"markdown":{"text":"# Hello"}}]}}"##.utf8)
        XCTAssertEqual(try ScreenshotOCRService.parse(valid), "# Hello")
        let failure = Data(#"{"errorCode":400,"errorMsg":"Bad image"}"#.utf8)
        XCTAssertThrowsError(try ScreenshotOCRService.parse(failure)) { error in
            XCTAssertEqual(error.localizedDescription, "Bad image")
        }
    }

    func testWritesFrontmatterAndDoesNotOverwriteExistingNote() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try ScreenshotOCRDocument.write(text: "Recognized text", filename: "IMG_001.PNG", date: date, directory: directory)
        let url = directory.appendingPathComponent("OCR IMG_001.PNG.md")
        let contents = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(contents.contains("tags: [\"ocr\"]\ncategories: [\"note\"]"))
        XCTAssertTrue(contents.contains("created: 2023-11-"))
        XCTAssertTrue(contents.hasSuffix("Recognized text\n"))
        XCTAssertThrowsError(try ScreenshotOCRDocument.write(text: "Replacement", filename: "IMG_001.PNG", date: date, directory: directory))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), contents)
    }
}

final class ScreenshotDeletionTests: XCTestCase {
    func testDeletionRequiresSelection() throws {
        XCTAssertNil(ScreenshotDeletion(selection: []))
    }

    func testSelectionIsSubmittedAsOneBatch() async throws {
        let request = try XCTUnwrap(ScreenshotDeletion(selection: ["a", "b"]))
        var calls: [Set<String>] = []
        try await request.submit(currentSelection: ["b", "a"]) { calls.append($0) }
        XCTAssertEqual(calls, [["a", "b"]])
    }

    func testChangedSelectionCannotDeleteEvenWhenCountMatches() async throws {
        let request = try XCTUnwrap(ScreenshotDeletion(selection: ["a"]))
        do {
            try await request.submit(currentSelection: ["b"]) { _ in XCTFail("Unexpected deletion") }
            XCTFail("A stale request must be rejected")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("selection changed"))
        }
    }

    func testCancellationAndFailureDoNotReportSuccess() async throws {
        let request = try XCTUnwrap(ScreenshotDeletion(selection: ["a"]))
        for code in [CocoaError.Code.userCancelled, .fileWriteNoPermission] {
            do {
                try await request.submit(currentSelection: ["a"]) { _ in throw CocoaError(code) }
                XCTFail("Unexpected success")
            } catch let error as CocoaError {
                XCTAssertEqual(error.code, code)
            }
        }
    }
}
