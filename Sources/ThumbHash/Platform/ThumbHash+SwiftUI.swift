#if canImport(SwiftUI) && canImport(CoreGraphics)
import CoreGraphics
import SwiftUI

extension ThumbHash {
    /// Decodes this `ThumbHash` directly into a SwiftUI `Image` (decorative, scaled at 1x).
    public func swiftUIImage() throws(ThumbHashError) -> Image {
        let cg = try cgImage()
        return Image(decorative: cg, scale: 1.0)
    }

    /// Average color as a SwiftUI `Color` (instant flat placeholder without running DCT decode).
    public var swiftUIAverageColor: Color {
        averageColor.swiftUIColor
    }
}

extension ThumbHashColor {
    /// Converts this color to a SwiftUI `Color` in sRGB color space.
    public var swiftUIColor: Color {
        Color(
            .sRGB,
            red: Double(red),
            green: Double(green),
            blue: Double(blue),
            opacity: Double(alpha)
        )
    }
}
#endif
