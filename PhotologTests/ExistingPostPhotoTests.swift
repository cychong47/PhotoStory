import ImageIO
import XCTest
@testable import Photolog

final class ExistingPostPhotoTests: XCTestCase {
    func testAppendPreservesMetadataAndOriginalFrontmatter() throws {
        let original = "---\ntitle: Original title\ndate: 2024-03-05T10:11:12+09:00\ndraft: true\ncategories: [Travel]\ncustom: keep-me\n---\nFirst paragraph.\n"
        let url = URL(fileURLWithPath: "/tmp/2024-03-05-original.md")
        let summary = try XCTUnwrap(PostIndexer.parse(fileURL: url, content: original))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PostDraftStore(storageURL: directory.appendingPathComponent("drafts.json"))
        let id = store.createDraft(from: summary, photos: [], appendedMarkdown: "![](/images/new.jpg)")
        let post = try XCTUnwrap(store.draft(for: id))
        XCTAssertEqual(post.title, "Original title")
        XCTAssertEqual(post.categories, ["Travel"])
        XCTAssertEqual(post.postDate, summary.date)
        XCTAssertEqual(post.markdownBody, "First paragraph.\n\n![](/images/new.jpg)")
        let saved = try XCTUnwrap(MarkdownGenerator.updatedExistingPost(original: original, fileURL: url, post: post))
        XCTAssertTrue(saved.hasPrefix("---\ntitle: Original title\ndate: 2024-03-05T10:11:12+09:00\ndraft: true\ncategories: [Travel]\ncustom: keep-me\n---\n"))
        post.title = "Changed title"
        let changed = try XCTUnwrap(MarkdownGenerator.updatedExistingPost(original: original, fileURL: url, post: post))
        XCTAssertTrue(changed.contains("title: Changed title"))
        XCTAssertTrue(changed.contains("draft: true\n"))
        XCTAssertTrue(changed.contains("custom: keep-me\n"))
    }

    func testExportFilenameDoesNotOverwriteExistingPhoto() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let existing = directory.appendingPathComponent("photo.jpg")
        try Data("existing".utf8).write(to: existing)
        let next = CurationStore.availableExportURL(in: directory, baseName: "photo", ext: "jpg")
        XCTAssertEqual(next.lastPathComponent, "photo-2.jpg")
        XCTAssertEqual(try Data(contentsOf: existing), Data("existing".utf8))
    }

    func testUndatedPostRemainsUndatedUntilDateIsEdited() throws {
        let original = "---\ntitle: Undated\ndraft: true\n---\nBody"
        let url = URL(fileURLWithPath: "/tmp/undated.md")
        let summary = try XCTUnwrap(PostIndexer.parse(fileURL: url, content: original))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PostDraftStore(storageURL: directory.appendingPathComponent("drafts.json"))
        let id = store.createDraft(from: summary, photos: [], appendedMarkdown: "![](/new.jpg)")
        let post = try XCTUnwrap(store.draft(for: id))
        let updated = try XCTUnwrap(MarkdownGenerator.updatedExistingPost(original: original, fileURL: url, post: post))
        XCTAssertFalse(updated.contains("\ndate:"))
        post.dateOverride = summary.date.addingTimeInterval(86400)
        let edited = try XCTUnwrap(MarkdownGenerator.updatedExistingPost(original: original, fileURL: url, post: post))
        XCTAssertTrue(edited.contains("\ndate:"))
    }

    @MainActor
    func testExportKeepsExistingImageAndReferencesNewFilename() async throws {
        let directory = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent(UUID().uuidString)
        let sourceDir = directory.appendingPathComponent("source")
        let targetDir = directory.appendingPathComponent("images")
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = sourceDir.appendingPathComponent("photo.jpg")
        let existing = targetDir.appendingPathComponent("photo.jpg")
        try Data("new".utf8).write(to: source)
        try Data("old".utf8).write(to: existing)
        let date = Date()
        let store = CurationStore()
        store.clusters = [EventCluster(name: "Event", assets: [CurationAsset(url: source, timestamp: date, pixelSize: .zero, isSelected: true)], startDate: date, endDate: date)]
        let profile = BlogProfile(name: "Test", staticImagesPath: targetDir.path, staticImagesSubpath: "", maxImageDimension: nil, stripEXIF: false)
        await store.export(profile: profile)
        XCTAssertNil(store.exportError)
        XCTAssertEqual(try Data(contentsOf: existing), Data("old".utf8))
        XCTAssertEqual(try Data(contentsOf: targetDir.appendingPathComponent("photo-2.jpg")), Data("new".utf8))
        XCTAssertTrue(try XCTUnwrap(store.exportedMarkdown).contains("photo-2.jpg"))
    }
}


final class MediaSafetyTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testNewPostCannotReplaceAnotherPostButPreviewCanBeSavedAgain() throws {
        let url = directory.appendingPathComponent("post.md")
        try MarkdownGenerator.saveNewPost(content: "preview", to: url, previousSave: nil)
        XCTAssertThrowsError(try MarkdownGenerator.saveNewPost(content: "other", to: url, previousSave: nil))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "preview")
        try MarkdownGenerator.saveNewPost(content: "final", to: url, previousSave: url)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "final")
    }

    func testInvalidImageNeverFallsBackToOriginal() throws {
        let source = directory.appendingPathComponent("broken.jpg")
        let output = directory.appendingPathComponent("output.jpg")
        try Data("private".utf8).write(to: source)
        XCTAssertThrowsError(try PhotoExporter.exportMedia(from: source, to: output, maxDimension: nil, stripEXIF: true))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["broken.jpg"])
    }

    func testResizeAndMetadataRemoval() throws {
        let source = directory.appendingPathComponent("photo.jpg")
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 20, height: 10, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let writer = try XCTUnwrap(CGImageDestinationCreateWithURL(source as CFURL, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(writer, try XCTUnwrap(ctx.makeImage()), [
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 32.0, kCGImagePropertyGPSLatitudeRef: "N"]
        ] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(writer))
        func properties(_ url: URL) throws -> NSDictionary {
            let image = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(image, 0, nil)) as NSDictionary
        }
        XCTAssertNotNil(try properties(source)[kCGImagePropertyGPSDictionary])
        for limit in [8, 40] {
            let output = directory.appendingPathComponent("output-\(limit).jpg")
            try PhotoExporter.exportMedia(from: source, to: output, maxDimension: limit, stripEXIF: true)
            let props = try properties(output)
            XCTAssertNil(props[kCGImagePropertyGPSDictionary])
            XCTAssertEqual(props[kCGImagePropertyPixelWidth] as? Int, min(limit, 20))
        }
    }

    func testRepeatedImportAndExportNeverReplaceOtherFiles() throws {
        let source = directory.appendingPathComponent("input.jpg")
        try Data("first".utf8).write(to: source)
        let first = try MediaStaging.stage(source, named: "photo.jpg", in: directory)
        try Data("second".utf8).write(to: source)
        let second = try MediaStaging.stage(source, named: "photo.jpg", in: directory)
        XCTAssertEqual(second.lastPathComponent, "photo-2.jpg")
        XCTAssertThrowsError(try PhotoExporter.exportMedia(from: second, to: first, maxDimension: nil, stripEXIF: false, reuseIdentical: true))
        XCTAssertEqual(try Data(contentsOf: first), Data("first".utf8))
        XCTAssertFalse(try PhotoExporter.exportMedia(from: source, to: second, maxDimension: nil, stripEXIF: false, reuseIdentical: true))
    }

    func testDateEditKeepsPublishedReferencesAndVideoSource() throws {
        let date = Date(timeIntervalSince1970: 1700000000)
        let profile = BlogProfile(name: "Test", staticImagesSubpath: "YYYY/MM")
        let published = ExportedPhoto(filename: "original.jpg", markdownPath: "/images/original.jpg",
                                      localURL: directory.appendingPathComponent("original.jpg"), exifDate: Date())
        XCTAssertEqual(published.dated(date, profile: profile), published)
        let video = ExportedPhoto(filename: "2020-05-01-clip.mov", markdownPath: "/images/2020-05-01-clip.mov",
                                  localURL: ExportedPhoto.stagingDirectory.appendingPathComponent("clip.mov"),
                                  exifDate: Date(), isVideo: true)
        let changed = video.dated(date, profile: profile)
        XCTAssertEqual(changed.localURL, video.localURL)
        XCTAssertTrue(changed.isVideo)
        XCTAssertEqual(changed.exportDate, date)
        XCTAssertTrue(changed.markdownPath.contains("/2023/11/"))
    }
}
