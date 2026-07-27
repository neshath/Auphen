import XCTest
@testable import AuphenCore

final class MetricsStoreTests: XCTestCase {
    func testMetricsStorePersistsSummary() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("json")
        let store = MetricsStore(storageURL: url)

        store.beginSession()
        store.record(distance: 120, velocity: 300, jerk: 40)
        store.recordActivation(targetActivated: true)
        store.endSession()

        let summary = store.currentSummary()
        XCTAssertEqual(summary.activations, 1)
        XCTAssertEqual(summary.targetsActivated, 1)
        XCTAssertGreaterThan(summary.distanceTravelled, 0)
        XCTAssertNotNil(summary.sessionEndedAt)
    }
}
