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
