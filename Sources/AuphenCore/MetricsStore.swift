import Foundation
import CoreGraphics

public final class MetricsStore {
    private let fileManager: FileManager
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let url: URL
    private let queue = DispatchQueue(label: "com.auphen.metrics", qos: .utility)
    private var summary = UsageSummary()
    private var sampleCount = 0
    private var lastPersistedAt = Date.distantPast
    private let samplePersistInterval: TimeInterval = 5

    public init(fileManager: FileManager = .default, storageURL: URL? = nil) {
        self.fileManager = fileManager
        self.url = storageURL ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("Auphen", isDirectory: true)
            .appendingPathComponent("metrics.json")
            ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("auphen-metrics.json")
        try? fileManager.createDirectory(at: self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: url), let loaded = try? decoder.decode(UsageSummary.self, from: data) {
            summary = loaded
        }
    }

    public func beginSession() {
        queue.sync {
            summary.sessionStartedAt = Date()
            summary.sessionEndedAt = nil
            persist()
        }
    }

    public func record(distance: Double, velocity: Double, jerk: Double) {
        queue.sync {
            summary.distanceTravelled += distance
            sampleCount += 1
            summary.averageVelocity = weightedAverage(current: summary.averageVelocity, new: velocity, count: sampleCount)
            summary.averageJerk = weightedAverage(current: summary.averageJerk, new: jerk, count: sampleCount)
            // Samples arrive about 30 times a second, so do not write to disk for each one.
            if Date().timeIntervalSince(lastPersistedAt) >= samplePersistInterval {
                persist()
            }
        }
    }

    public func recordActivation(targetActivated: Bool) {
        queue.sync {
            summary.activations += 1
            if targetActivated {
                summary.targetsActivated += 1
            }
            persist()
        }
    }

    public func endSession() {
        queue.sync {
            summary.sessionEndedAt = Date()
            persist()
        }
    }

    public func currentSummary() -> UsageSummary {
        queue.sync { summary }
    }

    public func reset() {
        queue.sync {
            summary = UsageSummary()
            sampleCount = 0
            persist()
        }
    }

    private func persist() {
        lastPersistedAt = Date()
        if let data = try? encoder.encode(summary) {
            try? data.write(to: url, options: [.atomic])
        }
    }

    private func weightedAverage(current: Double, new: Double, count: Int) -> Double {
        guard count > 0 else { return new }
        return current + ((new - current) / Double(count))
    }
}
