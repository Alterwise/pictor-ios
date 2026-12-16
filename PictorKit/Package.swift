// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PictorKit",
    platforms: [.macOS(.v15)],
    products: [
    ],
    targets: [
        // 纯逻辑：选区和坐标、标注文档、长图拼接、敏感信息识别、快捷键、文件和历史、出图排版。不依赖 AppKit，可单测。
        .target(name: "PictorCore"),
        .testTarget(name: "PictorCoreTests", dependencies: ["PictorCore"]),
    ]
)
