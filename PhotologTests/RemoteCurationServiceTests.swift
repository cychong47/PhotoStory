import XCTest
import AppKit
@testable import Photolog

@MainActor
final class RemoteCurationServiceTests: XCTestCase {
    func testWebFaviconContainsBundledTransparentPNG() throws {
        let html = RemoteWebPage.html
        let prefix = "data:image/png;base64,"
        let start = try XCTUnwrap(html.range(of: prefix)?.upperBound)
        let end = try XCTUnwrap(html[start...].firstIndex(of: "\""))
        let bytes = try XCTUnwrap(Data(base64Encoded: String(html[start..<end])))
        let image = try XCTUnwrap(NSBitmapImageRep(data: bytes))
        XCTAssertEqual(image.pixelsWide, 128)
        XCTAssertEqual(image.pixelsHigh, 128)
        XCTAssertTrue(image.hasAlpha)
    }

    func testHealthRequiresCodeAndServiceStops() async throws {
        let directory = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suite = "com.folio.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let profile = BlogProfile(id: UUID(), name: "Test", staticImagesPath: directory.appendingPathComponent("images").path, staticImagesSubpath: "", maxImageDimension: nil, stripEXIF: false)
        settings.profiles = [profile]
        settings.selectedProfileID = profile.id
        let curation = CurationStore()
        let source = directory.appendingPathComponent("test.jpg")
        try Data("test image".utf8).write(to: source)
        let photo = CurationAsset(url: source, filename: "test.jpg", timestamp: Date(), pixelSize: CGSize(width: 100, height: 100))
        curation.clusters = [EventCluster(name: "Test event", assets: [photo], startDate: photo.timestamp, endDate: photo.timestamp)]
        let runtimeDirectory = directory.appendingPathComponent("private-runtime")
        let runtimeURL = runtimeDirectory.appendingPathComponent("state.json")
        let service = RemoteCurationService(curation: curation, port: 18768, runtimeStore: RemoteRuntimeStore(directory: runtimeDirectory))
        let drafts = PostDraftStore(storageURL: directory.appendingPathComponent("drafts.json"))
        let draftID = drafts.createDraft(markdown: "Original", date: Date(), photos: [])
        service.start(settings: settings, drafts: drafts)
        defer { service.stop() }
        for _ in 0..<50 where service.status == "Starting" {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertEqual(service.status, "Running")
        let url = URL(string: "http://127.0.0.1:18768/api/health")!
        var request = URLRequest(url: url)
        let (_, unauthorized) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((unauthorized as? HTTPURLResponse)?.statusCode, 401)
        for path in ["preview", "save"] {
            var ocr = URLRequest(url: URL(string: "http://127.0.0.1:18768/api/ocr/\(path)")!)
            ocr.httpMethod = "POST"
            ocr.httpBody = Data("{}".utf8)
            let (_, response) = try await URLSession.shared.data(for: ocr)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 401)
        }
        request.setValue(service.accessCode, forHTTPHeaderField: "X-Photo-Story-Token")
        request.setValue(UUID().uuidString, forHTTPHeaderField: "X-Photo-Story-Session")
        let (data, authorized) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((authorized as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["status"] as? String, "ok")
        let state = try JSONDecoder().decode(RemoteRuntimeState.self, from: Data(contentsOf: runtimeURL))
        XCTAssertEqual(state.accessCode, service.accessCode)
        XCTAssertEqual(state.totalSessions, 1)
        XCTAssertEqual(state.sessions.count, 1)
        XCTAssertEqual(state.currentPhotos, 1)
        _ = try await URLSession.shared.data(for: request)
        let secondHeartbeat = try JSONDecoder().decode(RemoteRuntimeState.self, from: Data(contentsOf: runtimeURL))
        XCTAssertEqual(secondHeartbeat.totalSessions, 1)
        XCTAssertEqual(secondHeartbeat.sessions.first?.heartbeats, 2)
        request.setValue(UUID().uuidString, forHTTPHeaderField: "X-Photo-Story-Session")
        _ = try await URLSession.shared.data(for: request)
        let secondSession = try JSONDecoder().decode(RemoteRuntimeState.self, from: Data(contentsOf: runtimeURL))
        XCTAssertEqual(secondSession.totalSessions, 2)
        let fileAttributes = try FileManager.default.attributesOfItem(atPath: runtimeURL.path)
        let directoryAttributes = try FileManager.default.attributesOfItem(atPath: runtimeDirectory.path)
        XCTAssertEqual((fileAttributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertEqual((directoryAttributes[.posixPermissions] as? NSNumber)?.intValue, 0o700)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let cli = directory.appendingPathComponent("photolog")
        let compile = Process()
        compile.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        compile.arguments = ["swiftc", "-swift-version", "5", "-D", "CLI_TESTING", root.appendingPathComponent("Shared/RemoteRuntimeState.swift").path, root.appendingPathComponent("CLI/main.swift").path, "-o", cli.path]
        try compile.run()
        compile.waitUntilExit()
        XCTAssertEqual(compile.terminationStatus, 0)
        func invokeCLI(_ command: String) throws -> (Int32, String) {
            let task = Process()
            let output = Pipe()
            task.executableURL = cli
            task.arguments = [command]
            task.environment = ProcessInfo.processInfo.environment.merging(["PHOTOLOG_TEST_STATE_PATH": runtimeURL.path]) { _, new in new }
            task.standardOutput = output
            task.standardError = FileHandle.nullDevice
            try task.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            return (task.terminationStatus, String(decoding: data, as: UTF8.self))
        }
        let auth = try invokeCLI("auth")
        XCTAssertEqual(auth.0, 0)
        XCTAssertEqual(auth.1.trimmingCharacters(in: .whitespacesAndNewlines), service.accessCode)
        let stats = try invokeCLI("stats")
        XCTAssertEqual(stats.0, 0)
        XCTAssertTrue(stats.1.contains("Browser sessions started: 2"))
        XCTAssertFalse(stats.1.contains(service.accessCode))
        let sessionOutput = try invokeCLI("sessions")
        XCTAssertEqual(sessionOutput.0, 0)
        XCTAssertTrue(sessionOutput.1.contains("active"))
        XCTAssertFalse(sessionOutput.1.contains(service.accessCode))
        var staleState = secondSession
        staleState.pid = -1
        try JSONEncoder().encode(staleState).write(to: runtimeURL)
        XCTAssertNotEqual(try invokeCLI("auth").0, 0)
        _ = try await URLSession.shared.data(for: request)
        request.url = URL(string: "http://127.0.0.1:18768/api/events")!
        let (eventsData, _) = try await URLSession.shared.data(for: request)
        let events = try XCTUnwrap((try JSONSerialization.jsonObject(with: eventsData) as? [String: Any])?["events"] as? [[String: Any]])
        XCTAssertEqual(events.first?["name"] as? String, "Test event")
        request.url = URL(string: "http://127.0.0.1:18768/api/create")!
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        let (_, noSelection) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((noSelection as? HTTPURLResponse)?.statusCode, 400)
        request.url = URL(string: "http://127.0.0.1:18768/api/select")!
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: ["id": photo.id.uuidString, "selected": true])
        let (_, selection) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((selection as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(curation.totalSelectedCount, 1)
        let later = photo.timestamp.addingTimeInterval(3600)
        let laterURL = directory.appendingPathComponent("later.jpg")
        try Data("second image".utf8).write(to: laterURL)
        let second = CurationAsset(url: laterURL, filename: "later.jpg", timestamp: later, pixelSize: .zero)
        curation.clusters.append(EventCluster(name: "Later", assets: [second], startDate: later, endDate: later))
        let ids = curation.clusters.map { $0.id.uuidString }
        request.url = URL(string: "http://127.0.0.1:18768/api/events/merge")!
        request.httpBody = try JSONSerialization.data(withJSONObject: ["ids": [ids[0], ids[0]], "name": "Day", "selectAll": true])
        let (_, duplicate) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((duplicate as? HTTPURLResponse)?.statusCode, 400)
        request.httpBody = try JSONSerialization.data(withJSONObject: ["ids": ids, "name": "Day", "selectAll": true])
        let (_, merged) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((merged as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(curation.clusters.count, 1)
        XCTAssertEqual(curation.totalSelectedCount, 2)
        let (_, staleMerge) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((staleMerge as? HTTPURLResponse)?.statusCode, 409)
        request.url = URL(string: "http://127.0.0.1:18768/api/create")!
        request.httpBody = Data("{}".utf8)
        let (createdData, created) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((created as? HTTPURLResponse)?.statusCode, 200)
        let createdIDString = try XCTUnwrap((try JSONSerialization.jsonObject(with: createdData) as? [String: String])?["id"])
        let createdID = try XCTUnwrap(UUID(uuidString: createdIDString))
        let createdDraft = try XCTUnwrap(drafts.draft(for: createdID))
        XCTAssertTrue(createdDraft.markdownBody.contains("test.jpg"))
        XCTAssertEqual(createdDraft.photos.count, 2)
        XCTAssertEqual(createdDraft.markdownBody.components(separatedBy: "## ").count, 2)
        XCTAssertTrue(createdDraft.markdownBody.hasPrefix("## Day — "))
        let firstLink = try XCTUnwrap(createdDraft.markdownBody.range(of: "test.jpg"))
        let secondLink = try XCTUnwrap(createdDraft.markdownBody.range(of: "later.jpg"))
        XCTAssertLessThan(firstLink.lowerBound, secondLink.lowerBound)
        XCTAssertEqual(try JSONDecoder().decode(RemoteRuntimeState.self, from: Data(contentsOf: runtimeURL)).createdDrafts, 1)
        settings.profiles = []
        let (_, failedExport) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((failedExport as? HTTPURLResponse)?.statusCode, 400)
        XCTAssertEqual(drafts.autosavedDraftCount, 2)
        let revision = try XCTUnwrap(drafts.remoteDraft(for: draftID)?.revision)
        request.url = URL(string: "http://127.0.0.1:18768/api/draft")!
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: ["id": draftID.uuidString, "revision": revision, "title": "iPad", "markdown": "Edited"])
        let (_, saved) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((saved as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(drafts.draft(for: draftID)?.markdownBody, "Edited")
        let (_, stale) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((stale as? HTTPURLResponse)?.statusCode, 409)
        XCTAssertEqual(drafts.draft(for: draftID)?.markdownBody, "Edited")
        service.stop()
        XCTAssertEqual(service.status, "Stopped")
        XCTAssertTrue(service.accessCode.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: runtimeURL.path))
        XCTAssertNotEqual(try invokeCLI("auth").0, 0)
        service.start(settings: settings, drafts: drafts)
        for _ in 0..<50 where service.status == "Starting" {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertEqual(service.status, "Running")
        let restarted = try invokeCLI("auth")
        XCTAssertEqual(restarted.0, 0)
        XCTAssertNotEqual(restarted.1.trimmingCharacters(in: .whitespacesAndNewlines), auth.1.trimmingCharacters(in: .whitespacesAndNewlines))
        XCTAssertEqual(restarted.1.trimmingCharacters(in: .whitespacesAndNewlines), service.accessCode)
    }
}
