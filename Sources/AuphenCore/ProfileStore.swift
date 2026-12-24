import Foundation
import AppKit

public protocol ProfileLoading {
    func profile(for bundleIdentifier: String) -> AppProfile
    func allProfiles() -> [AppProfile]
}

public final class ProfileStore: ProfileLoading {
    private let fileManager: FileManager
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()
    private let directoryURL: URL
    private let bundledProfiles: [String: AppProfile]

    public init(fileManager: FileManager = .default, directoryURL: URL? = nil) {
        self.fileManager = fileManager
        self.directoryURL = directoryURL ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("Auphen", isDirectory: true)
            .appendingPathComponent("Profiles", isDirectory: true)
            ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AuphenProfiles", isDirectory: true)
        self.bundledProfiles = ProfileStore.loadBundledProfiles()
        try? fileManager.createDirectory(at: self.directoryURL, withIntermediateDirectories: true)
    }

    public func profile(for bundleIdentifier: String) -> AppProfile {
        let url = directoryURL.appendingPathComponent("\(bundleIdentifier).json")
        if let loaded = try? loadProfile(from: url) {
            return loaded
        }
        return bundledProfiles[bundleIdentifier] ?? bundledProfiles["Default"] ?? .default
    }

    public func allProfiles() -> [AppProfile] {
        let disk = (try? fileManager.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)) ?? []
        let loaded = disk.compactMap { try? loadProfile(from: $0) }
        let unique = Dictionary(grouping: loaded, by: \.bundleIdentifier).compactMap { $0.value.first }
        if unique.isEmpty {
            return Array(bundledProfiles.values).sorted { $0.bundleIdentifier < $1.bundleIdentifier }
        }
        return unique.sorted { $0.bundleIdentifier < $1.bundleIdentifier }
    }

    public func save(_ profile: AppProfile) throws {
        let url = directoryURL.appendingPathComponent("\(profile.bundleIdentifier).json")
        let data = try encoder.encode(profile)
        try data.write(to: url, options: [.atomic])
    }

    public func resetToDefaults() throws {
        let urls = (try? fileManager.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)) ?? []
        for url in urls {
            try? fileManager.removeItem(at: url)
        }
    }

    private func loadProfile(from url: URL) throws -> AppProfile {
        let data = try Data(contentsOf: url)
        return try decoder.decode(AppProfile.self, from: data)
    }

    private static func loadBundledProfiles() -> [String: AppProfile] {
        var profiles: [String: AppProfile] = [:]
        for name in ["Default", "Finder", "Safari", "Xcode", "Photoshop", "Blender"] {
            profiles[name] = bundledProfile(named: name)
        }
        if profiles["Default"] == nil {
            profiles["Default"] = .default
        }
        return profiles
    }

    private static func bundledProfile(named name: String) -> AppProfile? {
        var bundles: [Bundle] = []
#if SWIFT_PACKAGE
        bundles.append(.module)
#endif
        bundles.append(Bundle(for: ProfileStore.self))

        // Xcode and Swift Package Manager both flatten the folder, so look at the top level too.
        for bundle in bundles {
            for subdirectory in ["Profiles", nil] as [String?] {
                if let url = bundle.url(forResource: name, withExtension: "json", subdirectory: subdirectory),
                   let data = try? Data(contentsOf: url),
                   let profile = try? JSONDecoder().decode(AppProfile.self, from: data) {
                    return profile
                }
            }
        }
        return nil
    }
}
