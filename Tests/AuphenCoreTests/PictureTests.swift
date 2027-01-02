import XCTest
import AppKit
@testable import AuphenCore

final class PictureTests: XCTestCase {
    private let size = CGSize(width: 1200, height: 760)
    private func target(_ title: String, _ frame: CGRect) -> AXTarget {
        AXTarget(snapshot: AXTargetSnapshot(id: title, pid: 1, bundleIdentifier: nil, frame: frame, role: "AXButton", title: title, identifier: nil, enabled: true), element: nil)
    }
    private func picture(_ name: String, _ targets: [AXTarget], _ ranked: [(String, Double)], _ draw: (CALayer, [RankedTarget], [String: AXTarget]) -> Void) throws {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        NSColor(white: 0.96, alpha: 1).setFill(); CGRect(origin: .zero, size: size).fill()
        for t in targets {
            NSColor.white.setFill(); NSColor.gray.setStroke()
            let path = NSBezierPath(roundedRect: t.snapshot.frame, xRadius: 6, yRadius: 6); path.fill(); path.stroke()
            (t.snapshot.title! as NSString).draw(at: CGPoint(x: t.snapshot.frame.minX + 8, y: t.snapshot.frame.minY + 7), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.black])
        }
        let layer = CALayer(); layer.frame = CGRect(origin: .zero, size: size); layer.bounds = layer.frame
        draw(layer, ranked.map { RankedTarget(targetID: $0.0, score: 1, confidence: $0.1, distance: 10, predictedPoint: .zero) }, Dictionary(uniqueKeysWithValues: targets.map { ($0.id, $0) }))
        CATransaction.flush()
        layer.render(in: context.cgContext)
        NSGraphicsContext.restoreGraphicsState()
        let text = try XCTUnwrap(rep.representation(using: .png, properties: [:])).base64EncodedString()
        var rest = Substring(text)
        while !rest.isEmpty { print("PIC|\(name)|\(rest.prefix(3000))|"); rest = rest.dropFirst(3000) }
    }
    func testPictures() throws {
        let titles = ["New", "Open", "Save", "Share", "Export", "Print", "Undo", "Delete"]
        func bar(_ x: CGFloat, _ y: CGFloat) -> [AXTarget] { titles.enumerated().map { target($0.element, CGRect(x: x + CGFloat($0.offset) * 66, y: y, width: 58, height: 28)) } }
        let dial = CGPoint(x: 600, y: 380)
        let scenes: [(String, [AXTarget], [(String, Double)])] = [
            ("left", bar(40, 620), [("Save", 0.87), ("Open", 0.86), ("Share", 0.86), ("New", 0.7), ("Export", 0.7)]),
            ("righttop", bar(660, 720), [("Undo", 0.87), ("Print", 0.86), ("Delete", 0.86), ("Share", 0.7)])
        ]
        for (name, targets, ranked) in scenes {
            try picture("before-\(name)", targets, ranked) { OldRenderingEngine().render(in: $0, cursorPosition: dial, rankedTargets: $1, targetsByID: $2, profile: .default, showLabels: true) }
            try picture("after-\(name)", targets, ranked) { RenderingEngine().render(in: $0, cursorPosition: dial, rankedTargets: $1, targetsByID: $2, profile: .default, showLabels: true) }
        }
    }
}
