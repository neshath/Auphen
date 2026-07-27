import AppKit

public enum BrandAssets {
    public static func logoImage(preferredSize: CGFloat = 128) -> NSImage? {
        let resourceName = logoResourceName(for: preferredSize)
        return image(named: resourceName) ?? image(named: "AuphenLogo")
    }

    public static func templateLogoImage(preferredSize: CGFloat = 24) -> NSImage? {
        guard let copy = logoImage(preferredSize: preferredSize)?.copy() as? NSImage else {
            return nil
        }
        copy.isTemplate = true
        return copy
    }

    private static func logoResourceName(for preferredSize: CGFloat) -> String {
        let sizes = [16, 24, 32, 64, 128, 256, 512, 1024]
        let selected = sizes.first { CGFloat($0) >= preferredSize } ?? 1024
        return "AuphenLogo-\(selected)"
    }

    private static func image(named name: String) -> NSImage? {
        for bundle in candidateBundles {
            if let image = bundle.image(forResource: name) {
                return image
            }

            if let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "Brand") {
                return NSImage(contentsOf: url)
            }

            if let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "Resources/Brand") {
                return NSImage(contentsOf: url)
            }
        }

        return nil
    }

    private static var candidateBundles: [Bundle] {
        var bundles: [Bundle] = []
#if SWIFT_PACKAGE
        bundles.append(Bundle.module)
#endif
        bundles.append(Bundle(for: ProfileStore.self))
        bundles.append(.main)
        return bundles
    }
}
