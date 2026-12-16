// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PictorKit",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        // iOS 版（ios/ 目录的 Xcode 工程）引用这两个库。
        .library(name: "PictorCore", targets: ["PictorCore"]),
        .library(name: "PictorRender", targets: ["PictorRender"]),
    ],
    targets: [
        // 纯逻辑：选区和坐标、标注文档、长图拼接、敏感信息识别、快捷键、文件和历史、出图排版。不依赖 AppKit，可单测。
        .target(name: "PictorCore"),
        // 画底图和标注、导出图片、标注交互。只用 CoreGraphics、CoreText、CoreImage，Mac 和 iOS 共用（Mac App 以后切过来）。
        .target(
            name: "PictorRender",
            dependencies: ["PictorCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "PictorCoreTests", dependencies: ["PictorCore"]),
        .testTarget(name: "PictorRenderTests", dependencies: ["PictorCore", "PictorRender"]),
    ]
)
