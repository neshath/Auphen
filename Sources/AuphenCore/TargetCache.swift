import Foundation
import AppKit

public final class AccessibilityTargetCache {
    public struct CacheKey: Hashable, Sendable {
        public let bundleIdentifier: String
        public let screenSignature: String
        public let windowSignature: String

        public init(bundleIdentifier: String, screenSignature: String, windowSignature: String) {
            self.bundleIdentifier = bundleIdentifier
            self.screenSignature = screenSignature
            self.windowSignature = windowSignature
        }
    }

    private let scanner: AccessibilityScanning
    private var storage: [CacheKey: [AXTarget]] = [:]
    private var lastRefresh: [CacheKey: Date] = [:]
    private let queue = DispatchQueue(label: "com.auphen.accessibility-cache", qos: .userInitiated)

    public var refreshInterval: TimeInterval = 1.0

    public init(scanner: AccessibilityScanning = AccessibilityService()) {
        self.scanner = scanner
    }

    public func targets(for key: CacheKey, forceRefresh: Bool = false) -> [AXTarget] {
        queue.sync {
            if !forceRefresh, let refresh = lastRefresh[key], Date().timeIntervalSince(refresh) < refreshInterval, let cached = storage[key] {
                return cached
            }

            let fresh = scanner.scanFrontmostApplication()
            storage[key] = fresh
            lastRefresh[key] = Date()
            return fresh
        }
    }

    public func invalidate(for bundleIdentifier: String? = nil) {
        queue.sync {
            guard let bundleIdentifier else {
                storage.removeAll()
                lastRefresh.removeAll()
                return
            }

            let keys = storage.keys.filter { $0.bundleIdentifier == bundleIdentifier }
            for key in keys {
                storage.removeValue(forKey: key)
                lastRefresh.removeValue(forKey: key)
            }
        }
    }

    @MainActor
    public func makeKey(bundleIdentifier: String, screens: [NSScreen] = NSScreen.screens, windows: [NSWindow] = []) -> CacheKey {
        let screenSignature = screens.map { "\($0.frame.integral.debugDescription)-\($0.backingScaleFactor)" }.joined(separator: "|")
        let windowSignature = windows.map { "\($0.frame.integral.debugDescription)-\($0.isVisible)" }.joined(separator: "|")
        return CacheKey(bundleIdentifier: bundleIdentifier, screenSignature: screenSignature, windowSignature: windowSignature)
    }
}
