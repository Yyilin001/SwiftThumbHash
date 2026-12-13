# SwiftThumbHash

<p align="center">
  <strong>English</strong> | <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Swift-6.0-orange.svg" alt="Swift 6.0" />
  <img src="https://img.shields.io/badge/Platforms-iOS%20%7C%20macOS%20%7C%20tvOS%20%7C%20watchOS%20%7C%20visionOS%20%7C%20Linux-blue.svg" alt="Platforms" />
  <img src="https://img.shields.io/badge/Spec-evanw%2Fthumbhash-purple.svg" alt="evanw/thumbhash Spec" />
  <img src="https://img.shields.io/badge/License-MIT-green.svg" alt="MIT License" />
</p>

A modern, high-performance **Swift 6** implementation of Evan Wallace's [ThumbHash](https://github.com/evanw/thumbhash) compact binary image placeholder specification (~21–35 bytes, with alpha & aspect ratio support).

100% binary-compatible with the official JavaScript, Rust, Java, and Swift reference implementations — modernized as a clean Swift Package with strict concurrency, typed errors, safety against untrusted network data, Linux/server support, and faster SIMD + zero-heap-allocation DCT loops.

---

## Improvements Over the Upstream Reference File

| Area | Upstream `swift/ThumbHash.swift` | `SwiftThumbHash` |
| --- | --- | --- |
| **Packaging** | Mono-repo file, no `Package.swift` | Clean Swift Package Manager library (`import ThumbHash`) |
| **Swift 6 Concurrency** | Free functions, no `Sendable` / `Codable` | `ThumbHash: Hashable, Sendable, Codable` (JSON Base64 out of the box) |
| **Error & Crash Safety** | `assert(...)`, force-unwraps, OOB crash on truncated bytes or zero aspect ratio, crashes on sliced `Data` | Typed `throws(ThumbHashError)` upfront validation; immune to truncated bytes, zero aspect ratio, and sliced `Data` |
| **Cross-Platform** | `#if os(iOS)` & `#if os(macOS)` only | Pure Foundation core works on **Linux** (Vapor / Hummingbird), plus `#if canImport(...)` adapters for **iOS, iPadOS, macOS, tvOS, watchOS, visionOS** (`CGImage`, `UIImage`, `NSImage`, `SwiftUI.Image` & `Color`) |
| **Color Accuracy** | Relies on source `cgImage.colorSpace` (breaks on P3 / Grayscale / CMYK) | Normalizes inputs cleanly into sRGB before encoding |
| **Performance (Release `-O`, Apple Silicon)** | Encode `100×100`: `0.245 ms` · Decode `32×32`: `0.0387 ms` | Encode `100×100`: **`0.044 ms` (5.5× faster)** · Decode `32×32`: **`0.0139 ms` (2.8× faster)** |

---

## Requirements

- **Swift 6.0+**
- **Apple Platforms**: iOS 15+, iPadOS 15+, macOS 12+, tvOS 15+, watchOS 8+, visionOS 1+
- **Linux**: Ubuntu / Debian / Alpine with Swift 6.0+ (zero UI framework dependencies)

---

## Installation

Add `SwiftThumbHash` via Swift Package Manager:

```swift
dependencies: [
    .package(url: "https://github.com/Yyilin001/SwiftThumbHash.git", from: "1.0.0")
]
```

Then link the `ThumbHash` product to your target:

```swift
.target(
    name: "YourApp",
    dependencies: [
        .product(name: "ThumbHash", package: "SwiftThumbHash")
    ]
)
```

---

## Usage

### 1. Encode & Decode with UIKit / AppKit / CoreGraphics

```swift
import ThumbHash

// Encode (iOS / visionOS / tvOS / watchOS)
let hash = try ThumbHash(image: uiImage)
let base64 = hash.base64EncodedString   // e.g. ~34 chars to store in JSON / DB

// Decode from Base64 or raw Data (validated upfront; safe for untrusted payloads)
let restored = try ThumbHash(base64Encoded: base64)
let placeholder = try restored.uiImage()         // synchronous (~0.014 ms)
let asyncImage = try await restored.decodeUIImage() // off-main-thread
```

On macOS (`AppKit`):

```swift
let hash = try ThumbHash(image: nsImage)
let placeholder = try hash.nsImage()
```

### 2. SwiftUI Integration

```swift
import SwiftUI
import ThumbHash

struct PlaceholderView: View {
    let hash: ThumbHash

    var body: some View {
        Group {
            if let image = try? hash.swiftUIImage() {
                image
                    .resizable()
                    .interpolation(.high)
            } else {
                hash.swiftUIAverageColor
            }
        }
        .aspectRatio(CGFloat(hash.approximateAspectRatio), contentMode: .fit)
    }
}
```

### 3. Direct `Codable` JSON Support (iOS & Linux Server-Side Swift)

`ThumbHash` encodes and decodes directly as a Base64 string:

```swift
struct PhotoMessage: Codable, Sendable {
    let id: String
    let imageURL: URL
    let thumbHash: ThumbHash
}
```

### 4. Raw RGBA Core (Linux / Server-Side Swift, Zero UI Dependencies)

```swift
import Foundation
import ThumbHash

let hash = try ThumbHash(width: w, height: h, rgba: unpremultipliedRGBAData)
let decoded: ThumbHashRGBAImage = hash.decodeRGBA()
let avg: ThumbHashColor = hash.averageColor
let aspect: Float = hash.approximateAspectRatio
```

---

## Error Handling & Testing

All fallible initializers and conversions use Swift 6 typed throws (`throws(ThumbHashError)`):

- `invalidDimensions(width:height:)` — Dimensions outside `1...100` for raw RGBA encoding
- `invalidPixelBufferCount(expected:actual:)` — Byte count does not equal `width * height * 4`
- `invalidHashData(expectedMinimumBytes:actualBytes:)` — Truncated or incomplete binary payload
- `invalidAspectRatio` — Malformed header containing a zero aspect-ratio dimension
- `invalidBase64String` — Malformed Base64 input string
- `imageConversionFailed` — Platform graphics context or image creation failed

Run the Swift Testing suite (including official `evanw/thumbhash` golden vectors):

```bash
swift test
swift test -c release
```

---

## Companion Library

Want to render your 25-byte `ThumbHash` placeholder as a crisp GPU-accelerated progressive Bayer pixel-dither animation instead of a blurry wash? Pair it with [ProgressivePixelReveal](https://github.com/Yyilin001/ProgressivePixelReveal).

---

## Attribution & License

Based on the [ThumbHash](https://github.com/evanw/thumbhash) specification and reference implementation by **Evan Wallace**.

Released under the **MIT License**. See [LICENSE](LICENSE) for details.
