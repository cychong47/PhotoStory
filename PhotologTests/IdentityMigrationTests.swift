import XCTest
@testable import Photolog

final class IdentityMigrationTests: XCTestCase {
    func testLegacyGroupContainerProfilesTakePrecedenceOverFallbackDomain() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("preferences.plist")
        let profiles = Data("original profiles".utf8)
        let data = try PropertyListSerialization.data(fromPropertyList: ["blogProfiles": profiles], format: .xml, options: 0)
        try data.write(to: url)
        let result = IdentityMigration.legacySharedDefaults(fileURL: url) { ["blogProfiles": Data("fallback".utf8)] }
        XCTAssertEqual(result?["blogProfiles"] as? Data, profiles)
        try FileManager.default.removeItem(at: url)
        let fallback = IdentityMigration.legacySharedDefaults(fileURL: url) { ["selectedProfileID": "fallback"] }
        XCTAssertEqual(fallback?["selectedProfileID"] as? String, "fallback")
    }

    func testCopiesMissingSettingsWithoutOverwritingNewValues() throws {
        let suite = "IdentityMigrationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("new value", forKey: "existing")
        IdentityMigration.copyDefaults(["existing": "old value", "remoteServiceEnabled": true, "blogProfiles": Data([1, 2, 3])], to: defaults)
        XCTAssertEqual(defaults.string(forKey: "existing"), "new value")
        XCTAssertTrue(defaults.bool(forKey: "remoteServiceEnabled"))
        XCTAssertEqual(defaults.data(forKey: "blogProfiles"), Data([1, 2, 3]))
    }
}
