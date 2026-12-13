# SwiftThumbHash

<p align="center">
  <a href="README.md">English</a> | <strong>简体中文</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Swift-6.0-orange.svg" alt="Swift 6.0" />
  <img src="https://img.shields.io/badge/Platforms-iOS%20%7C%20macOS%20%7C%20tvOS%20%7C%20watchOS%20%7C%20visionOS%20%7C%20Linux-blue.svg" alt="Platforms" />
  <img src="https://img.shields.io/badge/Spec-evanw%2Fthumbhash-purple.svg" alt="evanw/thumbhash 规范" />
  <img src="https://img.shields.io/badge/License-MIT-green.svg" alt="MIT License" />
</p>

基于 Evan Wallace 的 [ThumbHash](https://github.com/evanw/thumbhash) 规范重构的现代 **Swift 6** 高性能实现：将任意图片（支持透明通道与纵横比）压缩为 **~21–35 字节**的紧凑占位数据。

与官方 JavaScript / Rust / Java / Swift 参考实现 **100% 二进制互通**（通过官方黄金测试向量校验），并按最新 Swift 6 标准提供独立 Swift Package、严格并发安全、强类型错误、畸形网络数据防崩溃校验、Linux 服务端支持以及 SIMD + 零堆分配优化。

---

## 相比官方单文件参考实现的改进

| 维度 | 官方 `swift/ThumbHash.swift` | `SwiftThumbHash` |
| --- | --- | --- |
| **工程封装** | 多语言混放仓库，无 `Package.swift` | 独立纯净 Swift Package（直接 `import ThumbHash`） |
| **Swift 6 并发与建模** | 全局自由函数，无 `Sendable` / `Codable` | `ThumbHash: Hashable, Sendable, Codable`（原生 JSON Base64 编解码） |
| **安全与防崩溃** | 使用 `assert` 和强制解包；截断字节、0 纵横比、切片 `Data` 均会崩溃 | 初始化阶段强类型 `throws(ThumbHashError)` 完整校验，杜绝越界、除零与切片崩溃 |
| **全平台覆盖** | 仅 `#if os(iOS)` / `#if os(macOS)` | 纯 Foundation 核心支持 **Linux 服务端 Swift**；通过 `#if canImport(...)` 覆盖 **iOS / iPadOS / macOS / tvOS / watchOS / visionOS**（`CGImage` / `UIImage` / `NSImage` / `SwiftUI.Image` & `Color`） |
| **色彩空间处理** | 依赖原图 `cgImage.colorSpace`（P3 / 灰度 / CMYK 易异常） | 编码前统一转换至标准 sRGB，色彩还原稳定 |
| **实测性能（Release `-O`，Apple Silicon）** | 编码 `100×100`：`0.245 ms` · 解码 `32×32`：`0.0387 ms` | 编码 `100×100`：**`0.044 ms`（提速 5.5×）** · 解码 `32×32`：**`0.0139 ms`（提速 2.8×）** |

---

## 环境要求

- **Swift 6.0+**
- **Apple 全平台**：iOS 15+、iPadOS 15+、macOS 12+、tvOS 15+、watchOS 8+、visionOS 1+
- **Linux**：支持 Swift 6.0+ 的任意发行版（纯 Foundation 核心，零 UI 依赖）

---

## 安装方式

通过 Swift Package Manager 添加依赖：

```swift
dependencies: [
    .package(url: "https://github.com/Yyilin001/SwiftThumbHash.git", from: "1.0.0")
]
```

并在 Target 中引入 `ThumbHash`：

```swift
.target(
    name: "YourApp",
    dependencies: [
        .product(name: "ThumbHash", package: "SwiftThumbHash")
    ]
)
```

---

## 使用示例

### 1. UIKit / AppKit / CoreGraphics 编解码

```swift
import ThumbHash

// 编码（自动处理 UIImage 的 EXIF 方向并归一化到 sRGB）
let hash = try ThumbHash(image: uiImage)
let base64 = hash.base64EncodedString   // 仅 ~34 字符，可直接随消息 JSON / 接口下发

// 从 Base64 或原始 Data 还原（初始化时即完成完整性校验，安全处理不可信网络数据）
let restored = try ThumbHash(base64Encoded: base64)
let placeholder = try restored.uiImage()            // 同步解码（约 0.014 ms）
let asyncImage = try await restored.decodeUIImage() // 后台线程异步解码
```

macOS（`AppKit`）：

```swift
let hash = try ThumbHash(image: nsImage)
let placeholder = try hash.nsImage()
```

### 2. SwiftUI 直接使用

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

### 3. 直接作为 `Codable` 字段放进接口模型

`ThumbHash` 自动序列化为 Base64 字符串：

```swift
struct PhotoMessage: Codable, Sendable {
    let id: String
    let imageURL: URL
    let thumbHash: ThumbHash
}
```

### 4. Linux / 服务端 Swift（零 UI 框架依赖）

```swift
import Foundation
import ThumbHash

let hash = try ThumbHash(width: w, height: h, rgba: unpremultipliedRGBAData)
let decoded: ThumbHashRGBAImage = hash.decodeRGBA()
let avg: ThumbHashColor = hash.averageColor
let aspect: Float = hash.approximateAspectRatio
```

---

## 错误处理与测试

所有可失败接口均使用 Swift 6 强类型抛出（`throws(ThumbHashError)`）：

- `invalidDimensions(width:height:)` — 原始 RGBA 编码尺寸超出 `1...100`
- `invalidPixelBufferCount(expected:actual:)` — 像素字节数不等于 `width * height * 4`
- `invalidHashData(expectedMinimumBytes:actualBytes:)` — 哈希数据过短或 AC 载荷被截断
- `invalidAspectRatio` — 头部包含非法 0 纵横比维度
- `invalidBase64String` — 非法 Base64 字符串
- `imageConversionFailed` — 平台图形上下文或图片转换失败

运行 Swift Testing 测试套件（包含官方 `evanw/thumbhash` 黄金向量校验）：

```bash
swift test
swift test -c release
```

---

## 配套推荐

如果你希望把 25 字节的 `ThumbHash` 占位图渲染成更具设计感的 GPU 渐进式像素点阵还原动画，而不是直接显示模糊缩略图，可以搭配使用 [ProgressivePixelReveal](https://github.com/Yyilin001/ProgressivePixelReveal)。

---

## 致谢与开源协议

本库基于 **Evan Wallace** 的 [ThumbHash](https://github.com/evanw/thumbhash) 规范与参考实现。

基于 **MIT License** 开源，详见 [LICENSE](LICENSE)。
