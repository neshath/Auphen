import XCTest
@testable import AuphenCore

final class ProfileStoreTests: XCTestCase {
    func testProfileStoreSavesAndLoadsProfiles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = ProfileStore(directoryURL: directory)
        let profile = AppProfile(
            bundleIdentifier: "TestApp",
            activationRadius: 333,
            preferredRoles: ["AXButton"],
            ignoredRoles: ["AXGroup"],
            pathColor: RGBAColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1),
            pathWidth: 4,
            maximumTargets: 4,
            showLabels: false,
            animationSpeed: 1.3
        )

        try store.save(profile)

        XCTAssertEqual(store.profile(for: "TestApp"), profile)
        XCTAssertTrue(store.allProfiles().contains(profile))
    }

    func testBundledProfilesAreLoaded() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = ProfileStore(directoryURL: directory)

        XCTAssertEqual(store.profile(for: "Finder").activationRadius, 240)
        XCTAssertTrue(store.profile(for: "Finder").preferredRoles.contains("AXStaticText"))
        XCTAssertEqual(store.profile(for: "An app with no profile").bundleIdentifier, "Default")
    }
}
