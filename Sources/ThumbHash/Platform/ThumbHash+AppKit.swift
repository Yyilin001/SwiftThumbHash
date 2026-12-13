#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import CoreGraphics
import Foundation

extension ThumbHash {
    /// Encodes an `NSImage` into a `ThumbHash`, safely handling any representation
    /// and normalizing pixels to sRGB.
    public init(image: NSImage) throws(ThumbHashError) {
        let size = image.size
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            throw .invalidDimensions(
                width: Self.safeDimensionInt(size.width),
                height: Self.safeDimensionInt(size.height)
            )
        }

        var proposedRect = NSRect(origin: .zero, size: size)
        guard let cg = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) else {
            throw .imageConversionFailed
        }

        try self.init(cgImage: cg)
    }

    /// Decodes this `ThumbHash` into an `NSImage` (~32px on its longest side).
    public func nsImage() throws(ThumbHashError) -> NSImage {
        let cg = try cgImage()
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    /// Decodes this `ThumbHash` off the caller's actor into an `NSImage`.
    public func decodeNSImage() async throws(ThumbHashError) -> NSImage {
        let cg = try await decodeCGImage()
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}

extension ThumbHashColor {
    /// Converts this color to an `NSColor` in sRGB color space.
    public var nsColor: NSColor {
        NSColor(
            srgbRed: CGFloat(red),
            green: CGFloat(green),
            blue: CGFloat(blue),
            alpha: CGFloat(alpha)
        )
    }
}
#endif
