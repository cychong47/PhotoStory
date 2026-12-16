import XCTest
@testable import Photolog

final class IdentityMigrationTests: XCTestCase {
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
